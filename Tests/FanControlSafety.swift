// Standalone regression runner: links Debug Sensors/Kit frameworks and injects
// hardware commands. It never launches Stats or contacts FanController.
import Foundation
import Kit
@testable import Sensors

@main
struct FanControlSafetyTests {
    private static func testDefaultProfiles(at url: URL) throws {
        var palmRest = Sensor(key: "Ts0P", name: "Palm Rest", value: 30, group: .system, type: .temperature, platforms: [])
        // Mac17,9 also reports TS0P. Unknown sensors stay in the list but
        // have invalid readings when "Show unknown sensors" is disabled.
        let other = Sensor(key: "TS0P", name: "TS0P", value: 40, group: .unknown, type: .temperature, platforms: [])
        let config = FanCurveController.defaultConfig(for: [palmRest, other])
        let withoutPalmRest = FanCurveController.defaultConfig(for: [])
        precondition(!withoutPalmRest.profiles.flatMap(\.temperatureRules).contains { $0.sensor == "Ts0P" },
                     "Macs without a palm-rest sensor must not require one")
        for (name, ceiling) in [("Quiet", 3500), ("Balanced", 7826), ("Performance", 7000)] {
            try config.encoded()!.write(to: url)
            let averages = HistoricalTemperatureAverages()
            var time: TimeInterval = 100
            var target = 0
            let controller = FanCurveController(configURL: url, applyTargets: { targets, reply in
                target = targets[0]!
                reply(true)
            }, restoreAutomatic: { preconditionFailure("Unexpected reset in \(name)") },
            runningApps: { [] }, now: { time })
            controller.setEnabled(true)
            let fan = Fan(id: 0, key: "F0Ac", name: "Fan", minSpeed: 2000, maxSpeed: 8000, value: 2000, mode: .automatic)
            let rules = controller.configuredTemperatureRules()
            func sample(_ temperature: Double, seconds: Int) {
                let sensors = ["Average CPU", "Tp04", "Hottest CPU"].map {
                    Sensor(key: $0, name: $0, value: temperature, group: .CPU, type: .temperature, platforms: [])
                } + [palmRest, other]
                for _ in 0..<seconds {
                    time += 1
                    let history = averages.update(sensors: sensors, rules: rules, invalidTemperatures: [other.key], sampledAt: time)
                    controller.update([fan] + sensors + history.sensors, invalidTemperatures: history.invalid.union([other.key]),
                                      sampledAt: time, freshness: 5)
                }
            }

            sample(45, seconds: 35)
            // Switch from Balanced using the histories collected while the
            // other profiles were inactive, just like the popup picker.
            controller.selectProfile(name)
            precondition(controller.activeProfileName == name)
            let idle = target
            palmRest.value = 34
            sample(45, seconds: 3)
            precondition(target == idle, "Brief palm-rest warmth should not cause a fan spike")
            sample(45, seconds: 40)
            precondition(target == (name == "Performance" ? 4500 : idle), "Only Performance should ventilate a warm palm rest")
            palmRest.value = 38
            sample(45, seconds: 40)
            precondition(target == (name == "Performance" ? 4800 : idle), "Palm-rest ventilation should level off")
            palmRest.value = 30
            sample(45, seconds: 40)
            precondition(target == idle, "Palm-rest ventilation must ease off as the surface cools")

            sample(85, seconds: 3)
            let burst = target
            sample(45, seconds: 35)
            precondition(target == idle, "\(name) must settle after a short build")
            sample(85, seconds: 35)
            precondition(target > idle && (burst - idle) * 3 <= target - idle,
                         "\(name) must damp a brief spike while still ramping under sustained load")
            sample(45, seconds: 35)
            sample(95, seconds: 1)
            precondition(target == ceiling, "\(name) must respond to very high heat immediately")
            controller.setEnabled(false)
        }
    }

    private static func testSensorKeyCase() {
        let palm = Sensor(key: "Ts0P", name: "Palm Rest", value: 34, group: .system, type: .temperature, platforms: [])
        let other = Sensor(key: "TS0P", name: "TS0P", value: 40, group: .unknown, type: .temperature, platforms: [])
        let rules = [palm, other].map { FanCurveRule(sensor: $0.key, averageSeconds: 30, points: []) }
        let averages = HistoricalTemperatureAverages()
        let both = averages.update(sensors: [palm, other], rules: rules, invalidTemperatures: [], sampledAt: 100)
        let keys = Dictionary(uniqueKeysWithValues: both.sensors.map { ($0.key, $0.value) })
        precondition(FanCurveMath.temperature(for: rules[0], keys: keys, names: [:]) == 34)
        precondition(FanCurveMath.temperature(for: rules[1], keys: keys, names: [:]) == 40)
        let failed = averages.update(sensors: [other, palm], rules: rules, invalidTemperatures: [palm.key], sampledAt: 101)
        precondition(failed.invalid == [rules[0].historicalSensorKey!], "A valid TS0P must not mask a failed palm rest")

        let missing = averages.update(sensors: [other], rules: rules, invalidTemperatures: [], sampledAt: 102)
        precondition(missing.invalid == [rules[0].historicalSensorKey!], "Missing palm rest must invalidate only its own history")
        let recovered = averages.update(sensors: [other, palm], rules: rules, invalidTemperatures: [], sampledAt: 103)
        precondition(recovered.sensors.first { $0.key == rules[0].historicalSensorKey }?.value == 34,
                     "Palm-rest history must restart without samples from TS0P")
    }

    // Menu bar values: watts round to whole numbers; other electrical
    // readings keep their tenth below 10.
    private static func testMenuBarValues() {
        for (value, text) in [(3.24, "3W"), (9.5, "10W"), (9.96, "10W"), (46.4, "46W"), (0.2, "0W")] {
            let power = Sensor(key: "PSTR", name: "Power", value: value, group: .system, type: .power, platforms: [])
            precondition(power.formattedMiniValue == text, "\(value)W must show as \(text), got \(power.formattedMiniValue)")
        }
        let voltage = Sensor(key: "VD0R", name: "Voltage", value: 3.24, group: .system, type: .voltage, platforms: [])
        precondition(voltage.formattedMiniValue == "3.2V", "Voltage must keep its tenth, got \(voltage.formattedMiniValue)")
    }

    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try testDefaultProfiles(at: directory.appendingPathComponent("defaults.json"))
        testSensorKeyCase()
        testMenuBarValues()
        let url = directory.appendingPathComponent("fan-curve.json")
        let temperatureRules = [FanCurveRule(sensor: "cpu", points: [
            FanCurvePoint(temp: 50, speed: 2000), FanCurvePoint(temp: 90, speed: 6000)
        ])]
        let profile = FanCurveProfile(name: "Test", temperatureRules: temperatureRules, appRules: [
            FanCurveAppRule(app: "Finder", speed: 2000)
        ])
        let performance = FanCurveProfile(name: "Performance", temperatureRules: temperatureRules, appRules: [
            FanCurveAppRule(app: "Finder", speed: 5000)
        ])
        let config = FanCurveConfig(activeProfile: "Test", profiles: [profile, performance])
        try config.encoded()!.write(to: url)

        var time: TimeInterval = 100
        var writes: [[Int: Int]] = []
        var resets = 0
        var replies: [(Bool) -> Void] = []
        var immediate = true
        let controller = FanCurveController(configURL: url, applyTargets: { targets, reply in
            writes.append(targets)
            if immediate { reply(true) } else { replies.append(reply) }
        }, restoreAutomatic: { resets += 1 }, runningApps: { ["finder"] }, now: { time })
        var cpu = Sensor(key: "cpu", name: "CPU", group: .CPU, type: .temperature, platforms: [])
        let fans: [Sensor_p] = [
            Fan(id: 0, key: "F0Ac", name: "Left", minSpeed: 2500, maxSpeed: 5500, value: 2500, mode: .automatic),
            Fan(id: 1, key: "F1Ac", name: "Right", minSpeed: 2300, maxSpeed: 5000, value: 2300, mode: .automatic)
        ]

        let averageRule = FanCurveRule(sensor: "cpu", averageSeconds: 10, points: temperatureRules[0].points)
        let shortAverageRule = FanCurveRule(sensor: "cpu", averageSeconds: 3, points: temperatureRules[0].points)
        let averageKey = averageRule.historicalSensorKey!
        let shortAverageKey = shortAverageRule.historicalSensorKey!
        let averages = HistoricalTemperatureAverages()
        func rolling(_ temperature: Double, at timestamp: TimeInterval, rules: [FanCurveRule] = [averageRule], invalid: Set<String> = []) -> (sensors: [Sensor], invalid: Set<String>) {
            cpu.value = temperature
            return averages.update(sensors: [cpu], rules: rules, invalidTemperatures: invalid, sampledAt: timestamp)
        }

        var historical = rolling(40, at: 100)
        precondition(historical.sensors.first?.value == 40, "historical averages must publish during warm-up")
        historical = rolling(60, at: 105)
        precondition(historical.sensors.first?.value == 50)
        historical = rolling(80, at: 110)
        precondition(historical.sensors.first?.value == 60, "samples exactly on the window boundary must remain included")
        historical = rolling(70, at: 111)
        precondition(historical.sensors.first?.value == 70, "samples older than the window must be evicted")
        precondition(historical.sensors.first?.key == averageKey)
        precondition(historical.sensors.first?.name == "CPU (10s average)")
        precondition(historical.sensors.first?.type == .temperature && historical.sensors.first?.isComputed == true)

        historical = rolling(0, at: 112, invalid: ["cpu"])
        precondition(historical.invalid == [averageKey], "invalid sources must invalidate their historical sensor")
        historical = rolling(90, at: 113)
        precondition(historical.sensors.first?.value == 90, "a valid sample after a failure must start fresh history")

        averages.reset()
        _ = rolling(40, at: 100, rules: [averageRule, shortAverageRule, averageRule])
        historical = rolling(60, at: 105, rules: [averageRule, shortAverageRule, averageRule])
        precondition(historical.sensors.count == 2, "duplicate configured requests must be deduplicated")
        precondition(historical.sensors.first(where: { $0.key == averageKey })?.value == 50)
        precondition(historical.sensors.first(where: { $0.key == shortAverageKey })?.value == 60, "different windows must retain independent histories")

        func sample(_ temperature: Double, invalid: Set<String> = [], age: TimeInterval = 0) {
            cpu.value = temperature
            controller.update([cpu] + fans, invalidTemperatures: invalid, sampledAt: time - age, freshness: 5)
        }

        controller.setEnabled(true)
        sample(50)
        precondition(writes.last == [0: 2500, 1: 2300], "inactive profile app rules must not apply")
        controller.selectProfile("Performance")
        precondition(writes.last == [0: 5000, 1: 5000], "the active profile's app rule must beat its temperature rule")
        controller.selectProfile("Test")
        precondition(writes.last == [0: 2500, 1: 2300], "profile selection must switch app rules together with temperature rules")
        sample(70)
        precondition(writes.last == [0: 4000, 1: 4000], "temperature rises must apply immediately")
        let stableCount = writes.count
        time += 1
        sample(70.2)
        precondition(writes.count == stableCount, "small temperature jitter must not change targets")
        sample(60)
        precondition(writes.count == stableCount, "decreases must wait for the settling interval")
        time += 3
        sample(60)
        precondition(writes.last == [0: 3000, 1: 3000])
        sample(90)
        precondition(writes.last == [0: 5500, 1: 5000], "maximum limits must be enforced")

        sample(50, invalid: ["cpu"])
        precondition(resets == 1, "failed temperature reads must restore automatic")
        let disabledCount = writes.count
        sample(90)
        precondition(writes.count == disabledCount, "a safety reset must disable custom control")

        controller.setEnabled(true)
        sample(70, age: 6)
        precondition(resets == 2, "stale samples must restore automatic")
        controller.setEnabled(true)
        sample(70)
        time += 6
        controller.checkFreshness()
        precondition(resets == 3, "stopped sampling must reset without another sample arriving")

        controller.setEnabled(true)
        controller.pollingAvailable = false
        sample(70)
        precondition(resets == 4, "paused polling must not permit custom control")
        controller.pollingAvailable = true

        immediate = false
        controller.setEnabled(true)
        sample(70)
        replies.removeFirst()(false)
        precondition(resets == 5, "failed hardware writes must restore automatic")
        controller.setEnabled(true)
        sample(70)
        precondition(!replies.isEmpty, "a failed target must be retried when control is re-enabled")
        controller.setEnabled(false)
        replies.removeFirst()(false)
        precondition(resets == 5, "obsolete completions must not affect a newer mode")

        controller.setEnabled(true)
        sample(70)
        controller.reapply()
        let obsolete = replies.removeFirst()
        obsolete(false)
        precondition(resets == 5, "profile reapplication must invalidate outstanding acknowledgements")
        replies.removeFirst()(true)
        controller.setEnabled(false)

        controller.invalidateSamples()
        let oldCount = writes.count
        controller.setEnabled(true)
        sample(90, age: 1)
        precondition(writes.count == oldCount, "pre-sleep samples must not be reused")
        controller.setEnabled(false)

        let extremes = [FanCurvePoint(temp: 50, speed: Int.min), FanCurvePoint(temp: 90, speed: Int.max)]
        precondition(FanCurveMath.interpolate(extremes, temperature: 70) == nil)
        precondition(FanCurveMath.interpolate(profile.temperatureRules[0].points, temperature: .nan) == nil)
        precondition(FanCurveMath.interpolate([FanCurvePoint(temp: 50, speed: 2000), FanCurvePoint(temp: 50, speed: 3000)], temperature: 50) == nil)
        let invalidConfig = FanCurveConfig(profiles: [FanCurveProfile(name: "Bad", temperatureRules: [FanCurveRule(sensor: "cpu", points: extremes)])])
        precondition(FanCurveConfig.parse(invalidConfig.encoded()!) == nil)
        precondition(FanCurveConfig.parse(Data("{broken".utf8)) == nil)

        // Usage rules can drive a profile without temperature rules. They also
        // fail safe when a configured source disappears, even if an app matches.
        let usageURL = directory.appendingPathComponent("usage-fan-curve.json")
        let usageRule = FanCurveUsageRule(source: .cpu, points: [
            FanCurveUsagePoint(usage: 0, speed: 2000), FanCurveUsagePoint(usage: 100, speed: 6000)
        ])
        let usageProfile = FanCurveProfile(name: "Usage", temperatureRules: [], usageRules: [usageRule], appRules: [
            FanCurveAppRule(app: "Finder", speed: 5000)
        ])
        try FanCurveConfig(profiles: [usageProfile]).encoded()!.write(to: usageURL)
        var usageValues: [FanCurveUsageSource: Double] = [:]
        var usageWrites: [[Int: Int]] = []
        var usageResets = 0
        let usageController = FanCurveController(configURL: usageURL, applyTargets: { targets, reply in
            usageWrites.append(targets)
            reply(true)
        }, restoreAutomatic: { usageResets += 1 }, runningApps: { ["finder"] },
        usageValues: { usageValues }, now: { time })
        usageController.setEnabled(true)
        usageController.update(fans, invalidTemperatures: [], sampledAt: time, freshness: 5)
        precondition(usageResets == 1 && usageWrites.isEmpty, "missing usage must restore automatic even with an app override")

        usageValues[.cpu] = 50
        usageController.setEnabled(true)
        usageController.update(fans, invalidTemperatures: [], sampledAt: time, freshness: 5)
        precondition(usageWrites.last == [0: 5000, 1: 5000], "the app rule must beat a lower usage target")
        usageValues[.cpu] = 100
        time += 1
        usageController.update(fans, invalidTemperatures: [], sampledAt: time, freshness: 5)
        precondition(usageWrites.last == [0: 5500], "usage must raise the first fan and respect its hardware limit")
        usageValues.removeAll()
        usageController.update(fans, invalidTemperatures: [], sampledAt: time, freshness: 5)
        precondition(usageResets == 2, "lost usage readings must restore automatic")

        let mixedProfile = FanCurveProfile(name: "Mixed", temperatureRules: temperatureRules, usageRules: [usageRule])
        try FanCurveConfig(profiles: [mixedProfile]).encoded()!.write(to: usageURL)
        usageController.setEnabled(true)
        usageController.update([cpu] + fans, invalidTemperatures: [], sampledAt: time, freshness: 5)
        precondition(usageResets == 3, "a temperature target must not mask missing usage")

        let sliderURL = directory.appendingPathComponent("fan-slider.json")
        let sliderController = FanSliderController(configURL: sliderURL)
        precondition(sliderController.snappedSpeed(4200, minimum: 2500, maximum: 7000) == 4200)
        precondition(FileManager.default.fileExists(atPath: sliderURL.path), "the slider config must be created beside the fan config")
        let sliderConfig = FanSliderConfig(enabled: true, notches: [3000, 4000, 5000])
        try sliderConfig.encoded()!.write(to: sliderURL)
        precondition(sliderController.snappedSpeed(4200, minimum: 2500, maximum: 7000) == 4000)

        try Data("{broken".utf8).write(to: url)
        controller.setEnabled(true)
        sample(70)
        precondition(resets == 6, "invalid configuration must restore automatic")
        print("Fan-control safety regressions passed (batching, limits, hysteresis, temperature/usage safety, stopped polling, failed writes, obsolete replies, wake samples, invalid numbers/config).")
    }
}
