//
//  constants.swift
//  Kit
//
//  Created by Serhiy Mytrovtsiy on 15/04/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa

public struct Popup_c_s {
    public let width: CGFloat = 280
    public let height: CGFloat = 300
    public let margins: CGFloat = 8
    public let spacing: CGFloat = 2
    public let headerHeight: CGFloat = 42
    public let separatorHeight: CGFloat = 30
    public let radius: CGFloat = 6
    public let processHeight: CGFloat = 22
    public let dashboardHeight: CGFloat = 120
}

public struct Settings_c_s {
    public let width: CGFloat = 540
    public let height: CGFloat = 480
    public let margin: CGFloat = 10
}

public struct Widget_c_s {
    public let width: CGFloat = 32
    public var height: CGFloat {
        get {
            let systemHeight = NSApplication.shared.mainMenu?.menuBarHeight
            return (systemHeight == 0 ? 22 : systemHeight) ?? 22
        }
    }
    public var margin: CGPoint {
        get { CGPoint(x: 0, y: 2) }
    }
    public let spacing: CGFloat = 0
}

// Horizontal layout of the two-row menu bar widgets (CPU/RAM, network speed
// and stack). Tests/WidgetTuner changes `current` live and exports it as JSON
// to hardcode as these defaults; the app itself never changes it. Values from
// the 2026-12-17 tuning, apart from the stack's minimum column width.
public struct WidgetMetrics: Codable, Equatable {
    public struct CPURAM: Codable, Equatable {
        /// Space before the labels, or before the values when labels are off.
        public var leading: CGFloat = 0
        /// Between the label column and the value column.
        public var labelGap: CGFloat = 1
        /// Space after the value column.
        public var trailing: CGFloat = 1
        /// "left", "center" or "right" within the label column.
        public var labelAlignment: String = "center"
        /// "left", "center" or "right" within the two-digit value column.
        public var valueAlignment: String = "right"
    }

    public struct Speed: Codable, Equatable {
        /// Space before the icon, or before the values when the icon is on the right or off.
        public var leading: CGFloat = 0
        /// Centre of a two-row arrow's shaft, from the start of the icon slot.
        public var arrowX: CGFloat = 3
        /// Where values start after a left icon, from the leading edge.
        public var textX: CGFloat = 7
        /// Between a number and its unit.
        public var unitGap: CGFloat = 0
        /// Space after the values or the right icon.
        public var trailing: CGFloat = 0
    }

    public struct Stack: Codable, Equatable {
        /// Space before the first column.
        public var leading: CGFloat = 0
        /// Between columns.
        public var columnGap: CGFloat = 0
        /// Added to every two-row column's text width.
        public var columnPadding: CGFloat = 1.5
        /// Narrowest text width a two-row column reserves.
        public var minimumColumnWidth: CGFloat = 18
        /// Space after the last column.
        public var trailing: CGFloat = 0
    }

    public var cpuRam = CPURAM()
    public var speed = Speed()
    public var stack = Stack()

    public init() {}

    public static var current = WidgetMetrics()

    /// The x offset that places `width` in `column` for a "left", "center" or "right" alignment.
    public static func offset(_ width: CGFloat, in column: CGFloat, alignment: String) -> CGFloat {
        switch alignment {
        case "center": return (column - width) / 2
        case "right": return column - width
        default: return 0
        }
    }
}

public struct Constants {
    public static let Popup: Popup_c_s = Popup_c_s()
    public static let Settings: Settings_c_s = Settings_c_s()
    public static let Widget: Widget_c_s = Widget_c_s()
    
    public static let defaultProcessIcon = NSWorkspace.shared.icon(forFile: "/bin/bash")
}

public enum ModuleType: Int {
    case CPU
    case RAM
    case GPU
    case disk
    case sensors
    case network
    case battery
    case bluetooth
    case clock
    case remote
    
    case combined
    
    public var stringValue: String {
        switch self {
        case .CPU: return "CPU"
        case .RAM: return "RAM"
        case .GPU: return "GPU"
        case .disk: return "Disk"
        case .sensors: return "Sensors"
        case .network: return "Network"
        case .battery: return "Battery"
        case .bluetooth: return "Bluetooth"
        case .clock: return "Clock"
        case .remote: return "Remote"
        case .combined: return ""
        }
    }
    
    public var activityMonitorTab: Int? {
        switch self {
        case .CPU: return 0
        case .RAM: return 1
        case .disk: return 3
        case .network: return 4
        case .battery: return 2
        default: return nil
        }
    }
}
