//
//  EnergyMode.swift
//  Kit
//
//  Reads the macOS Energy Mode directly and reports changes.
//  Changing the mode still goes through fancontrold (see FanControllerClient.swift).
//

import Cocoa
import IOKit.ps
import SystemConfiguration

/// macOS Energy Mode. Any user can read it; changing it needs fancontrold
/// because Apple has no public API for that.
public enum EnergyMode: String, Codable, CaseIterable {
    case low
    case automatic
    case high

    /// `pmset powermode` numbering: 0 automatic, 1 low, 2 high.
    init?(pmsetValue: Int) {
        switch pmsetValue {
        case 0: self = .automatic
        case 1: self = .low
        case 2: self = .high
        default: return nil
        }
    }

    public var title: String {
        switch self {
        case .low: return localizedString("Low Power")
        case .automatic: return localizedString("Automatic")
        case .high: return localizedString("High Power")
        }
    }

    /// Identity color for the popup: the badge, the switch and the battery drawing.
    public var color: NSColor {
        switch self {
        case .low: return .systemMint
        case .automatic: return .systemBlue
        case .high: return .systemPurple
        }
    }

    /// Battery fill color for the menu bar and the popup battery drawing. Like
    /// macOS paints the battery yellow in Low Power Mode, only the modes that
    /// differ from the default recolor the battery; Automatic keeps its normal colors.
    public var batteryTint: NSColor? {
        self == .automatic ? nil : self.color
    }

    public var symbolName: String {
        switch self {
        case .low: return "leaf.fill"
        case .automatic: return "gauge.with.dots.needle.50percent"
        case .high: return "flame.fill"
        }
    }

    public func symbol(size: CGFloat, weight: NSFont.Weight = .semibold, color: NSColor? = nil) -> NSImage? {
        var config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
        config = config.applying(NSImage.SymbolConfiguration(paletteColors: [color ?? self.color]))
        let image = NSImage(systemSymbolName: self.symbolName, accessibilityDescription: self.title)
            ?? NSImage(systemSymbolName: "circle.fill", accessibilityDescription: self.title)
        return image?.withSymbolConfiguration(config)
    }
}

public enum EnergyModeSource: String, CaseIterable {
    case battery
    case ac

    fileprivate var ioKitName: String {
        switch self {
        case .battery: return kIOPMBatteryPowerKey
        case .ac: return kIOPMACPowerKey
        }
    }
}

/// Stored Energy Mode of every power source the Mac has settings for.
public struct EnergyModeSnapshot: Equatable {
    /// The source powering the Mac now; nil for anything else, such as a UPS.
    public let currentSource: EnergyModeSource?
    /// Sources with settings, battery first. Desktops only have AC.
    public let sources: [EnergyModeSource]
    public let modes: [EnergyModeSource: EnergyMode]
    public let supportedModes: [EnergyModeSource: [EnergyMode]]

    /// The mode in effect right now.
    public var current: EnergyMode? {
        self.currentSource.flatMap { self.modes[$0] }
    }
}

/// Keeps the current Energy Mode without fancontrold. It reads the PM preferences
/// that `pmset powermode` edits (about 0.3 ms) whenever powerd republishes its
/// active settings, Low Power Mode toggles, or a caller asks for a refresh.
public final class EnergyModeMonitor {
    public static let shared = EnergyModeMonitor()
    /// Posted on the main queue with the new `EnergyModeSnapshot?` as the object.
    public static let didChange = Notification.Name("StatsEnergyModeDidChange")

    private typealias CopyActivePreferences = @convention(c) () -> Unmanaged<CFDictionary>?
    private typealias FeatureIsAvailable = @convention(c) (CFString, CFString) -> Bool

    private static let currentSettingsKey = "State:/IOKit/PowerManagement/CurrentSettings" as CFString

    private let queue = DispatchQueue(label: "eu.exelban.Stats.EnergyModeMonitor", qos: .utility)
    private let copyActivePreferences: CopyActivePreferences?
    private let featureIsAvailable: FeatureIsAvailable?
    private var store: SCDynamicStore? = nil
    private var lowPowerObserver: NSObjectProtocol? = nil
    private var latest: EnergyModeSnapshot? = nil

    private init() {
        // Both are exported by IOKit but missing from the public headers.
        let handle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        self.copyActivePreferences = dlsym(handle, "IOPMCopyActivePMPreferences").map { unsafeBitCast($0, to: CopyActivePreferences.self) }
        self.featureIsAvailable = dlsym(handle, "IOPMFeatureIsAvailable").map { unsafeBitCast($0, to: FeatureIsAvailable.self) }

        self.queue.sync {
            self.latest = self.read()
            self.observe()
        }
        self.lowPowerObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: nil
        ) { [weak self] _ in self?.refresh() }
    }

    /// The last value read; never blocks on powerd.
    public var snapshot: EnergyModeSnapshot? {
        self.queue.sync { self.latest }
    }

    /// Re-reads in the background and posts `didChange` if the value changed.
    public func refresh() {
        self.queue.async { self.update() }
    }

    /// Re-reads now and returns the result, posting `didChange` if it changed.
    @discardableResult
    public func refreshNow() -> EnergyModeSnapshot? {
        self.queue.sync {
            self.update()
            return self.latest
        }
    }

    private func update() {
        let value = self.read()
        guard value != self.latest else { return }
        self.latest = value
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didChange, object: value)
        }
    }

    private func observe() {
        var context = SCDynamicStoreContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        guard let store = SCDynamicStoreCreate(nil, "Stats.EnergyModeMonitor" as CFString, { _, _, info in
            guard let info else { return }
            Unmanaged<EnergyModeMonitor>.fromOpaque(info).takeUnretainedValue().update()
        }, &context) else { return }
        SCDynamicStoreSetNotificationKeys(store, [Self.currentSettingsKey] as CFArray, nil)
        // The callback runs on this queue, so it can call update() directly.
        guard SCDynamicStoreSetDispatchQueue(store, self.queue) else { return }
        self.store = store
    }

    private func read() -> EnergyModeSnapshot? {
        guard let copy = self.copyActivePreferences,
              let preferences = copy()?.takeRetainedValue() as? [String: Any] else { return nil }

        var sources: [EnergyModeSource] = []
        var modes: [EnergyModeSource: EnergyMode] = [:]
        var supported: [EnergyModeSource: [EnergyMode]] = [:]
        for source in EnergyModeSource.allCases {
            guard let settings = preferences[source.ioKitName] as? [String: Any] else { continue }
            sources.append(source)
            modes[source] = Self.mode(from: settings)
            supported[source] = self.supportedModes(source)
        }
        guard !sources.isEmpty else { return nil }

        return EnergyModeSnapshot(currentSource: Self.currentSource(), sources: sources, modes: modes, supportedModes: supported)
    }

    /// Current macOS keeps the `pmset powermode` value (0 automatic, 1 low,
    /// 2 high) under `LowPowerMode`; older releases stored two booleans.
    /// Same rule as fancontrold, so both always agree.
    static func mode(from settings: [String: Any]) -> EnergyMode? {
        let low = (settings["LowPowerMode"] as? NSNumber)?.intValue
        let high = (settings["HighPowerMode"] as? NSNumber)?.intValue
        if high == 1, low == nil || low == 0 { return .high }
        return low.flatMap(EnergyMode.init(pmsetValue:))
    }

    private func supportedModes(_ source: EnergyModeSource) -> [EnergyMode] {
        guard let available = self.featureIsAvailable else { return [.automatic] }
        let name = source.ioKitName as CFString
        return EnergyMode.allCases.filter { mode in
            switch mode {
            case .low: return available("LowPowerMode" as CFString, name)
            case .automatic: return true
            case .high: return available("HighPowerMode" as CFString, name)
            }
        }
    }

    private static func currentSource() -> EnergyModeSource? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return nil }
        return EnergyModeSource.allCases.first { $0.ioKitName == type }
    }
}
