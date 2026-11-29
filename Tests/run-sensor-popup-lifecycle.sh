#!/bin/sh
set -eu
build_dir="${1:-/private/tmp/stats-build}"
test_dir="$(mktemp -d /private/tmp/stats-sensor-popup.XXXXXX)"
trap 'rm -rf "$test_dir"' EXIT
python3 - "$test_dir" <<'PY'
from pathlib import Path
import plistlib, sys, uuid
root = Path(sys.argv[1])
source = Path('Modules/Sensors/popup.swift').read_text().split('internal class FanView:')[0]
source = source.replace('import Kit', 'import Kit\n@testable import Sensors', 1)
source = source.replace('internal class Popup:', 'final class SensorPopupUnderTest:', 1)
source = source.replace('FanControlView', 'PopupFanControlFixture')
source = source.replace('private var chartHistory:', 'var chartHistory:', 1)
source = source.replace('FanController.shared.resetFanControl()', 'PopupFanControlFixture.resets += 1')
fixtures = '''
final class PopupFanControlFixture: NSStackView {
    static var instances: [PopupFanControlFixture] = []
    static var resets = 0
    var sizeCallback: (() -> Void)
    let fans: [Fan]
    var mode = Kit.FanMode.custom
    var updates = 0
    init(fans: [Fan], width: CGFloat, callback: @escaping () -> Void) {
        self.fans = fans
        self.sizeCallback = callback
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 44))
        Self.instances.append(self)
    }
    required init?(coder: NSCoder) { fatalError() }
    func update(_ fan: Fan) { updates += 1 }
}
'''
(root / 'Popup.swift').write_text(source + fixtures)
contents = root / 'SensorPopup.app/Contents'
(contents / 'MacOS').mkdir(parents=True)
with (contents / 'Info.plist').open('wb') as file:
    plistlib.dump({'CFBundleIdentifier': 'local.stats.sensor-popup-tests.' + uuid.uuid4().hex,
                  'CFBundleExecutable': 'SensorPopup', 'CFBundlePackageType': 'APPL'}, file)
PY
cat > "$test_dir/main.swift" <<'SWIFT'
import Cocoa
import Kit
@testable import Sensors

NSApplication.shared.setActivationPolicy(.prohibited)
guard let domain = Bundle.main.bundleIdentifier, domain.hasPrefix("local.stats.sensor-popup-tests.") else { fatalError("Isolated preferences required") }
defer { UserDefaults.standard.removePersistentDomain(forName: domain) }
Store.shared.set(key: "sensor_F0Ac_popup", value: true)
Store.shared.set(key: "sensor_cpu_popup", value: true)
let fan = Fan(id: 0, key: "F0Ac", name: "Test fan", minSpeed: 2000, maxSpeed: 6000, value: 2500, mode: .automatic)
var temperature = Sensor(key: "cpu", name: "Test CPU", group: .CPU, type: .temperature, platforms: [])
temperature.value = 55
let popup = SensorPopupUnderTest()
popup.setup([fan, temperature])
precondition(!popup.contentLoaded && popup.arrangedSubviews.isEmpty, "Sensor controls must load only when needed")
precondition(PopupFanControlFixture.instances.count == 1, "The shared fan controller must exist before the popup opens")
let controller = PopupFanControlFixture.instances[0]
for _ in 0..<3 {
    popup.prepareForDisplay()
    precondition(popup.contentLoaded && !popup.arrangedSubviews.isEmpty)
    precondition(PopupFanControlFixture.instances.count == 1, "Reopening a popup must not recreate and reapply the fan controller")
    precondition(controller.mode == .custom, "Closing and reopening the popup must retain its fan mode")
    popup.releaseContent()
    precondition(!popup.contentLoaded && popup.arrangedSubviews.isEmpty, "Hidden sensor controls must be released")
    let updates = controller.updates
    popup.usageCallback([fan, temperature])
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    precondition(controller.updates > updates, "The retained fan controller must receive readings while its popup is closed")
}
let history = popup.chartHistory["cpu"]!
precondition(history.snapshot().compactMap { $0 }.count == 3, "Sensor chart history must retain hidden samples")
popup.prepareForDisplay()
precondition(popup.chartHistory["cpu"] === history, "Reopening must reuse the accumulated chart history")
precondition(PopupFanControlFixture.resets == 0, "Popup lifecycle must not reset fan modes")
print("Sensor popup lifecycle passed (deferred controls, retained controller/mode, hidden readings and persistent chart history; fan boundaries mocked).")
SWIFT
xcrun swiftc -module-cache-path "$build_dir/ModuleCache.noindex" -I Kit/lldb \
    -F "$build_dir/Build/Products/Debug" -framework Sensors -framework Kit \
    -Xlinker -rpath -Xlinker "$build_dir/Build/Products/Debug" \
    "$test_dir/Popup.swift" "$test_dir/main.swift" \
    -o "$test_dir/SensorPopup.app/Contents/MacOS/SensorPopup"
"$test_dir/SensorPopup.app/Contents/MacOS/SensorPopup"
