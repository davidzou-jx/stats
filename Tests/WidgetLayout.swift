// Standalone regressions for widget sizing and combined-group layout. The
// runner supplies the actual CombinedGroup layout method with fake modules,
// so it never starts Stats, creates menu bar items, or opens the database.
import Cocoa
@testable import Kit

private struct LayoutFailure: Error, CustomStringConvertible {
    let description: String
}

@main
struct WidgetLayoutTests {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard let domain = Bundle.main.bundleIdentifier, domain.hasPrefix("local.stats.widget-layout-tests.") else {
            throw LayoutFailure(description: "Tests require their own preference domain")
        }
        defer { UserDefaults.standard.removePersistentDomain(forName: domain) }
        try self.testMenuBarLayout()
        try self.testMenuBarUpdates()
        try self.testCoalescedWidthUpdates()
        try self.testStackSmallWidthChanges()
        try self.testSpeedWithoutIcons()
        try self.testShortSpeedMinimumWidth()
        try self.testSpeedArrowGap()
        try self.testSpeedArrowHeight()
        try self.testSpeedUnitColumn()
        try self.testSpeedDigitWidths()
        try self.testCombinedGroups()
        try self.testGroupResizeTiming()
        try self.testCombinedDisplayMigration()
        try self.testGroupedSummaries()
        try self.testAlternateGroupClicks()
        try self.testCPURAMWidget()
        try self.testStackColumnProfile()
        print("Widget layout regressions passed (exact widths, resize timing, coalescing, stable hierarchy, visibility, ordering, compact speeds, arrow gap and height, unit column, separators, empty groups, summary migration/routing, alternate group clicks, the CPU/RAM widget and fixed sensor columns).")
    }

    private static func expect(_ condition: Bool, _ message: String) throws {
        if !condition { throw LayoutFailure(description: message) }
    }

    private static func drainUpdates() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
    }

    private static func draw(_ view: NSView) {
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
    }

    private static func testMenuBarLayout() throws {
        let view = MenuBarView()
        let first = NSView(frame: NSRect(x: 90, y: 2, width: 20, height: 18))
        first.identifier = NSUserInterfaceItemIdentifier(widget_t.mini.rawValue)
        let second = NSView(frame: NSRect(x: 90, y: 2, width: 30.5, height: 18))
        second.identifier = NSUserInterfaceItemIdentifier(widget_t.speed.rawValue)
        view.addWidget(first)
        view.addWidget(second)
        let width = view.recalculate([.mini, .speed, .stack])
        try self.expect(first.frame.minX == 0 && second.frame.minX == 20, "Widgets must be adjacent without extra group margins")
        try self.expect(width == 50.5 && width == second.frame.maxX, "Group width must end at the last displayed widget")
        try self.expect(first.frame.minY == 2 && second.frame.minY == 2, "Horizontal layout must preserve vertical alignment")
        view.recalculate([.speed, .mini])
        try self.expect(second.frame.minX == 0 && first.frame.minX == 30.5, "Ordering must update the same layout used for sizing")
        view.removeWidget(type: .speed)
        try self.expect(view.recalculate([.mini, .speed]) == 20, "A missing widget must not reserve width")
        view.removeWidget(type: .mini)
        try self.expect(view.recalculate([.mini, .speed]) == 0, "An empty group must reserve no width")
    }

    private static func testMenuBarUpdates() throws {
        let module = "Layout regression"
        CombinedGroups.shared.setGroup(1, for: module)
        Store.shared.set(key: "\(module)_widget", value: "mini,speed")
        let bar = MenuBar(moduleName: module)
        let firstView = WidgetWrapper(.mini, title: module, frame: NSRect(x: 0, y: 2, width: 20, height: 18))
        let secondView = WidgetWrapper(.speed, title: module, frame: NSRect(x: 0, y: 2, width: 30.5, height: 18))
        let first = SWidget(.mini, defaultWidget: .mini, module: module, item: firstView, image: NSImage())
        let second = SWidget(.speed, defaultWidget: .mini, module: module, item: secondView, image: NSImage())
        first.position = 0
        second.position = 1
        bar.append(first)
        bar.append(second)
        var coherent = true
        bar.callback = { [weak bar] in
            guard let bar else { return }
            let end = bar.view.subviews.map { $0.frame.maxX }.max() ?? 0
            coherent = coherent && bar.view.frame.width == end
        }
        bar.enable()
        self.drainUpdates()
        try self.expect(bar.view.frame.width == 50.5 && coherent, "Adding widgets must notify the group only after layout and width agree")
        firstView.setWidth(18.5)
        secondView.setWidth(10)
        self.drainUpdates()
        try self.expect(bar.view.frame.width == 28.5 && coherent, "Both small and large widget resizes must propagate to the group")
        second.isActive = false
        second.disable()
        self.drainUpdates()
        try self.expect(bar.view.frame.width == 18.5 && bar.view.subviews.count == 1 && coherent, "Hiding widgets must remove their reserved width")
        second.isActive = true
        second.enable()
        self.drainUpdates()
        first.position = 1
        second.position = 0
        NotificationCenter.default.post(name: .widgetRearrange, object: nil, userInfo: ["module": module])
        try self.expect(secondView.frame.minX == 0 && firstView.frame.minX == 10 && coherent, "Reordering must preserve the total width")
        first.isActive = false
        first.disable()
        second.isActive = false
        second.disable()
        self.drainUpdates()
        try self.expect(bar.view.frame.width == 0 && bar.view.subviews.isEmpty && coherent, "Removing all widgets must remove the entire group width")
        bar.disable()
    }

    private static func testStackSmallWidthChanges() throws {
        let stack = StackWidget(title: "Layout stack", config: ["Preview": ["Values": "7,7"]], preview: true)
        self.draw(stack)
        self.drainUpdates()
        let width = stack.frame.width
        for surplus in [CGFloat(1), CGFloat(2)] {
            stack.setFrameSize(NSSize(width: width + surplus, height: stack.frame.height))
            stack.shadowSize = stack.frame.size
            self.draw(stack)
            self.drainUpdates()
            try self.expect(stack.frame.width == width, "Stack must not retain \(surplus) points from an older, wider value")
        }
    }

    private static func testCoalescedWidthUpdates() throws {
        let widget = WidgetWrapper(.speed, title: "Rapid width changes", frame: NSRect(x: 0, y: 2, width: 20, height: 18))
        var delivered: [CGFloat] = []
        widget.widthHandler = {
            precondition(Thread.isMainThread)
            delivered.append(widget.frame.width)
        }
        widget.setWidth(30)
        widget.setWidth(25)
        widget.setWidth(22)
        self.drainUpdates()
        try self.expect(delivered == [22], "Only the latest measured width should resize the menu bar, without intermediate stale widths")
        delivered.removeAll()
        widget.setWidth(35)
        widget.setWidth(22)
        self.drainUpdates()
        try self.expect(delivered.isEmpty, "A burst ending at the current width must not resize the status item")
    }

    private static func testSpeedWithoutIcons() throws {
        for mode in ["oneRow", "twoRows"] {
            var widths: [CGFloat] = []
            for alignment in ["left", "right"] {
                let title = "Layout speed \(mode) \(alignment)"
                Store.shared.set(key: "\(title)_speed_mode", value: mode)
                Store.shared.set(key: "\(title)_speed_shortUnits", value: true)
                Store.shared.set(key: "\(title)_speed_iconAlignment", value: alignment)
                let speed = SpeedWidget(title: title, config: ["Icon": "none"])
                speed.setValue(input: 20_000, output: 2_500_000)
                self.draw(speed)
                self.drainUpdates()
                widths.append(speed.frame.width)
            }
            try self.expect(widths[0] == widths[1], "An absent icon must not add padding when its saved alignment is right")
        }
    }

    private static func testShortSpeedMinimumWidth() throws {
        // Automatic units never need more than one digit, a point and a digit
        // ("9.9M") or two digits ("99M"), so every speed shares one width.
        let samples: [(Int64, Int64)] = [
            (0, 0), (500, 5_500), (15_700, 99_400), (99_500, 880_000),
            (8_947_141, 478_678), (150_000_000, 45_000), (999_600, 2_000_000_000)
        ]
        for mode in ["oneRow", "twoRows"] {
            let title = "Layout short minimum \(mode)"
            Store.shared.set(key: "\(title)_speed_mode", value: mode)
            Store.shared.set(key: "\(title)_speed_shortUnits", value: true)
            let speed = SpeedWidget(title: title, config: ["Icon": "none"])
            let measure = { (input: Int64, output: Int64) -> CGFloat in
                speed.setValue(input: input, output: output)
                self.draw(speed)
                self.drainUpdates()
                return speed.frame.width
            }
            let widths = samples.map { measure($0.0, $0.1) }
            let minimum = widths[0]
            try self.expect(widths.allSatisfy { $0 == minimum },
                            "Every automatic speed must keep one width in \(mode): \(widths)")
            let font = mode == "oneRow"
                ? NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
                : NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .light)
            let value = "9.9M".widthOfString(usingFont: font).rounded(.up)
            try self.expect(minimum <= (mode == "oneRow" ? 2 * (value + 2) : value),
                            "Speeds must reserve two digits, a point and a unit, no more, in \(mode)")
            for (unit, scale): (String, Int64) in [("KB", 1_000), ("MB", 1_000_000), ("GB", 1_000_000_000), ("TB", 1_000_000_000_000)] {
                Store.shared.set(key: "\(title)_speedUnit", value: unit)
                let fixed = [Int64(0), scale / 2, scale * 55 / 10, scale * 10, scale * 99].map { measure($0, $0) }
                try self.expect(Set(fixed).count == 1 && fixed[0] <= minimum,
                                "Fixed \(unit) speeds up to 99 must keep one width: \(fixed)")
                try self.expect(measure(150 * scale, 0) > fixed[0], "Three-digit fixed-unit values must still expand to fit")
            }
            Store.shared.set(key: "\(title)_speedUnit", value: NetworkSpeedUnitAuto)
            try self.expect(measure(4_000, 7_000) == minimum, "Shorter values must return to the stable minimum width")
        }
    }

    // Draws a speed widget at 4x and returns, per pixel column, whether the
    // top or bottom half has ink.
    private static func inkColumns(_ view: NSView, scale: CGFloat = 4) -> (top: [Bool], bottom: [Bool]) {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale),
                                   pixelsHigh: Int(view.bounds.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = view.bounds.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        view.displayIgnoringOpacity(view.bounds, in: NSGraphicsContext.current!)
        NSGraphicsContext.restoreGraphicsState()
        let half = rep.pixelsHigh / 2
        let inked = { (rows: Range<Int>) in
            (0..<rep.pixelsWide).map { x in rows.contains { y in (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2 } }
        }
        return (inked(0..<half), inked(half..<rep.pixelsHigh))
    }

    private static func testSpeedArrowGap() throws {
        // The widest two-row value sits just clear of the arrowheads.
        let title = "Layout speed arrow gap"
        Store.shared.set(key: "\(title)_speed_mode", value: "twoRows")
        Store.shared.set(key: "\(title)_speed_shortUnits", value: true)
        let speed = SpeedWidget(title: title, config: ["Icon": "arrows"])
        speed.setValue(input: 9_900_000, output: 5_500)
        self.draw(speed)
        self.drainUpdates()
        let columns = self.inkColumns(speed)
        let inked = zip(columns.top, columns.bottom).map { $0 || $1 }
        guard let arrowStart = inked.firstIndex(of: true),
              let arrowEnd = inked[arrowStart...].firstIndex(of: false),
              let textStart = inked[arrowEnd...].firstIndex(of: true) else {
            throw LayoutFailure(description: "The speed arrows and values must both be drawn")
        }
        let gap = CGFloat(textStart - arrowEnd) / 4
        try self.expect(gap >= 0.75 && gap <= 2, "Two-row speed values need a small gap after the arrows, got \(gap)pt")
    }

    private static func testSpeedArrowHeight() throws {
        // Each arrow spans its row's digits, within half a point at either end.
        let title = "Layout speed arrow height"
        Store.shared.set(key: "\(title)_speed_mode", value: "twoRows")
        Store.shared.set(key: "\(title)_speed_shortUnits", value: true)
        for order in ["oi", "io"] {
            Store.shared.set(key: "\(title)_speed_displayValue", value: order)
            let speed = SpeedWidget(title: title, config: ["Icon": "arrows"])
            speed.setValue(input: 9_900_000, output: 5_500) // 9.9M and 5.5K: no descenders
            self.draw(speed)
            self.drainUpdates()
            let scale: CGFloat = 4
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(speed.bounds.width * scale),
                                       pixelsHigh: Int(speed.bounds.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = speed.bounds.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            speed.displayIgnoringOpacity(speed.bounds, in: NSGraphicsContext.current!)
            NSGraphicsContext.restoreGraphicsState()
            let inked = { (x: Int, y: Int) in (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2 }
            let arrowColumns = 0..<Int(WidgetMetrics.current.speed.textX * scale)
            let textColumns = arrowColumns.upperBound..<rep.pixelsWide
            let half = rep.pixelsHigh / 2
            for rows in [0..<half, half..<rep.pixelsHigh] {
                let extent = { (columns: Range<Int>) -> ClosedRange<Int>? in
                    let ys = rows.filter { y in columns.contains { inked($0, y) } }
                    guard let first = ys.first, let last = ys.last else { return nil }
                    return first...last
                }
                guard let arrow = extent(arrowColumns), let text = extent(textColumns) else {
                    throw LayoutFailure(description: "Each speed row must draw an arrow and a value (\(order))")
                }
                try self.expect(abs(arrow.lowerBound - text.lowerBound) <= 2 && abs(arrow.upperBound - text.upperBound) <= 2,
                                "Arrows must span their row's digits (\(order)): arrow rows \(arrow), digit rows \(text) at 4x")
            }
        }
    }

    private static func testSpeedUnitColumn() throws {
        // Right-aligned values keep the left edges of different unit letters in
        // one column; a plain right-aligned string would offset K from M by ~2pt.
        let title = "Layout speed unit column"
        Store.shared.set(key: "\(title)_speed_mode", value: "twoRows")
        Store.shared.set(key: "\(title)_speed_shortUnits", value: true)
        let speed = SpeedWidget(title: title, config: ["Icon": "none"])
        for (input, output) in [(16_000, 880_000), (880_000, 16_000), (5_500, 2_000_000_000)] as [(Int64, Int64)] {
            speed.setValue(input: input, output: output)
            self.draw(speed)
            self.drainUpdates()
            let columns = self.inkColumns(speed)
            let unitStart = { (row: [Bool]) -> Int? in
                guard let last = row.lastIndex(of: true), let gap = row[..<last].lastIndex(of: false) else { return nil }
                return gap + 1
            }
            guard let top = unitStart(columns.top), let bottom = unitStart(columns.bottom) else {
                throw LayoutFailure(description: "Both speed rows must draw a number and a unit")
            }
            try self.expect(abs(top - bottom) <= 2, "Unit letters must share a left edge, got \(top) and \(bottom) at 4x")
        }
    }

    private static func testSpeedDigitWidths() throws {
        // Input/output pairs read from the user's recording. Every input has
        // three digits and the same prefix; smaller outputs fit that column.
        let samples: [(Int64, Int64)] = [
            (331, 7), (332, 8), (335, 5), (347, 4), (351, 14), (411, 41),
            (376, 1800), (347, 69), (345, 8), (372, 16), (357, 22),
            (369, 35), (390, 44), (366, 25), (350, 11), (359, 15)
        ]
        for mode in ["oneRow", "twoRows"] {
            for changingInput in [true, false] {
                let title = "Layout speed digits \(mode) \(changingInput)"
                Store.shared.set(key: "\(title)_speed_mode", value: mode)
                Store.shared.set(key: "\(title)_speed_shortUnits", value: true)
                let speed = SpeedWidget(title: title, config: ["Icon": "arrows"])
                var widths: [CGFloat] = []
                for (value, recordedOther) in samples {
                    let other: Int64 = mode == "twoRows" ? recordedOther : 7
                    speed.setValue(input: (changingInput ? value : other) * 1000,
                                   output: (changingInput ? other : value) * 1000)
                    self.draw(speed)
                    self.drainUpdates()
                    widths.append(speed.frame.width)
                }
                try self.expect(Set(widths).count == 1,
                                "Changing speed digits must not resize \(mode) for either direction: \(widths)")
            }
        }
    }

    private static func testCombinedGroups() throws {
        for spacing in [CGFloat(0), CGFloat(1), CGFloat(4)] {
            for separators in [false, true] {
                let first = GroupModuleFixture(width: 20)
                let second = GroupModuleFixture(width: 30.5)
                let empty = GroupModuleFixture(width: 0)
                let disabled = GroupModuleFixture(width: 90, active: false)
                let group = CombinedGroupLayoutFixture()
                group.modules = [first, empty, disabled, second]
                group.spacing = spacing
                group.separator = separators
                group.recalculate()
                let gap = separators ? spacing * 2 + 1 : spacing
                try self.expect(first.menuBar.view.frame.minX == 0 && second.menuBar.view.frame.minX == 20 + gap,
                                "Group spacing must only be applied between visible modules")
                try self.expect(group.view.frame.width == 50.5 + gap && group.menuBarItem!.length == group.view.frame.width,
                                "The status item must equal widget widths plus the actual separator and configured spacing")
                let lengthChanges = group.menuBarItem!.changes
                group.recalculate()
                try self.expect(group.menuBarItem!.changes == lengthChanges, "An unchanged group must not request another native menu bar resize")
                try self.expect(first.menuBar.view.detachments == 0 && second.menuBar.view.detachments == 0,
                                "Live resizing must preserve attached module views and their drawing hierarchy")
                first.menuBar.view.setFrameSize(NSSize(width: 18.5, height: 22))
                group.recalculate()
                try self.expect(group.menuBarItem!.length == 49 + gap, "Shrinking a module must shrink the combined status item")
                second.menuBar.activeWidgets = []
                group.recalculate()
                try self.expect(group.menuBarItem!.length == 18.5 && group.view.subviews.count == 1,
                                "A single module must have no separator or outer gap")
                first.menuBar.activeWidgets = []
                group.recalculate()
                try self.expect(group.menuBarItem!.length == 0 && group.view.subviews.isEmpty, "Empty combined groups must not keep margins")
                group.iconOnly = true
                group.recalculate()
                try self.expect(group.menuBarItem!.length == AppIcon.size.width && group.view.subviews.count == 1,
                                "Icon-only mode must reserve exactly the icon's width")
            }
        }
    }

    private static func testGroupResizeTiming() throws {
        let speed = GroupModuleFixture(width: 22)
        let sensors = GroupModuleFixture(width: 42)
        let group = CombinedGroupLayoutFixture()
        group.modules = [speed, sensors]
        group.spacing = 4
        let coordinator = GroupResizeCoordinatorFixture()
        coordinator.groups = [1: group]
        coordinator.connect(speed)
        coordinator.connect(sensors)
        group.recalculate()
        for width: CGFloat in [28, 22, 35, 22] {
            speed.menuBar.view.setFrameSize(NSSize(width: width, height: 22))
            speed.menuBar.callback?()
            try self.expect(group.view.frame.width == width + 46 && group.menuBarItem!.length == sensors.menuBar.view.frame.maxX,
                            "The outer group must resize in the same pass as its widgets, before another frame can display a larger right margin")
        }
        try self.expect(sensors.menuBar.view.detachments == 0, "Speed digit changes must not detach the following sensors")
    }

    private static func testCombinedDisplayMigration() throws {
        Store.shared.remove("CombinedModules_display")
        Store.shared.set(key: "CombinedModules_icon", value: true)
        try self.expect(CombinedModulesWidget.current == .icon, "Legacy icon preferences must survive the new display selector")
        Store.shared.set(key: "CombinedModules_icon", value: false)
        try self.expect(CombinedModulesWidget.current == .widgets, "Legacy widget preferences must survive the new display selector")
        for display in [CombinedModulesWidget.widgets, .icon, .bars, .rings, .dial] {
            CombinedModulesWidget.current = display
            try self.expect(CombinedModulesWidget.current == display, "Each display selection must persist")
        }
        CombinedModulesWidget.current = .widgets
    }

    private static func testGroupedSummaries() throws {
        let cpu = GroupModuleFixture(width: 30, type: .CPU, name: "CPU")
        let ram = GroupModuleFixture(width: 40, type: .RAM, name: "RAM")
        let first = CombinedGroupLayoutFixture()
        let second = CombinedGroupLayoutFixture()
        first.modules = [cpu]
        second.modules = [ram]
        let coordinator = GroupResizeCoordinatorFixture()
        coordinator.groups = [1: first, 2: second]
        coordinator.connect(cpu)
        coordinator.connect(ram)
        for mode in [CombinedModulesWidget.bars, .rings, .dial] {
            CombinedModulesWidget.current = mode
            cpu.summaryCallback?(.CPU, 0.25)
            ram.summaryCallback?(.RAM, 0.75)
            try self.expect(first.menuBarItem?.button?.toolTip == "CPU: 25%", "CPU summaries must stay in the CPU group")
            try self.expect(second.menuBarItem?.button?.toolTip == "RAM: 75%", "RAM summaries must stay in the RAM group")
            cpu.summaryCallback?(.CPU, .nan)
            try self.expect(first.menuBarItem?.button?.toolTip?.contains("25%") == false, "An invalid sample must clear the old summary value")
            try self.expect(second.menuBarItem?.button?.toolTip == "RAM: 75%", "One group's invalid sample must not clear another group")
            cpu.summaryCallback?(.CPU, 2)
            try self.expect(first.menuBarItem?.button?.toolTip == "CPU: 100%", "Summary values must be clamped before drawing")
            let length = first.menuBarItem?.length
            let changes = first.menuBarItem?.changes
            first.recalculate()
            try self.expect(first.menuBarItem?.length == length && first.menuBarItem?.changes == changes, "An unchanged summary must preserve its menu width")
            self.draw(first.summary)
        }
        CombinedModulesWidget.current = .widgets
        first.recalculate()
        try self.expect(cpu.menuBar.view.superview === first.view, "Switching back must restore the group's original widgets")
        try self.expect(first.view.subviews.count == 1, "The summary must leave the group when switching back to widgets")
        let sensors = CombinedGroupLayoutFixture()
        sensors.modules = [GroupModuleFixture(width: 20, hasSummary: false)]
        CombinedModulesWidget.current = .bars
        sensors.recalculate()
        try self.expect(sensors.view.subviews.first is AppIcon, "Groups without summary-capable modules must keep an accessible menu item")
        CombinedModulesWidget.current = .widgets
    }

    private static func testAlternateGroupClicks() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 30, height: 22), styleMask: .borderless, backing: .buffered, defer: false)
        let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 30, height: 22), styleMask: .borderless, backing: .buffered, defer: false)
        let group = CombinedGroupLayoutFixture()
        group.menuBarItem?.button?.window = window
        func click(_ window: NSWindow) -> NSEvent {
            NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let event = click(window)
        try self.expect(event.window === window, "Click tests must target their own invisible window")
        CombinedModulesWidget.current = .widgets
        group.modifierFlags = [.maskAlternate]
        try self.expect(group.handleAlternateClick(event) == nil && group.moduleClicks == 1, "Option-click must open module details when group details are the default")
        group.combinedModulesPopup = false
        try self.expect(group.handleAlternateClick(event) == nil && group.combinedClicks == 1, "Option-click must open group details when module details are the default")
        try self.expect(group.handleAlternateClick(click(other)) != nil, "A group must not consume another group's clicks")
        group.modifierFlags = [.maskAlternate, .maskCommand]
        try self.expect(group.handleAlternateClick(event) != nil, "Command-click must keep its normal behavior")
        group.modifierFlags = [.maskAlternate]
        group.combinedModulesModifierKeys = [58, 60]
        try self.expect(group.handleAlternateClick(event) != nil, "A configured chord must require every modifier")
        group.modifierFlags = [.maskAlternate, .maskShift]
        try self.expect(group.handleAlternateClick(event) == nil, "The configured Option-Shift chord must open alternate details")
        CombinedModulesWidget.current = .bars
        try self.expect(group.handleAlternateClick(event) != nil, "Summary display clicks must keep their combined popup")
        CombinedModulesWidget.current = .widgets
    }

    private static func testCPURAMWidget() throws {
        for (value, text) in [(0.0, "0%"), (0.004, "0%"), (0.05, "5%"), (0.585, "59%"), (0.994, "99%"), (0.995, "99%"), (1.0, "99%"), (1.7, "99%"), (-0.2, "0%")] {
            try self.expect(CPURAMWidget.format(value, percentageSign: true) == text, "\(value) must display as \(text)")
        }
        try self.expect(CPURAMWidget.format(nil, percentageSign: true) == "-" && CPURAMWidget.format(.nan, percentageSign: false) == "-",
                        "Missing readings must show a placeholder")
        try self.expect(CPURAMWidget.format(0.42, percentageSign: false) == "42", "The percentage sign must be optional")

        let stack = StackWidget(title: "CPU/RAM stack reference", config: nil)
        var widths: [String: CGFloat] = [:]
        for label in ["full", "short", "none"] {
            for sign in [true, false] {
                let title = "CPU/RAM \(label) \(sign)"
                Store.shared.set(key: "\(title)_cpu_ram_label", value: label)
                Store.shared.set(key: "\(title)_cpu_ram_percentageSign", value: sign)
                let widget = CPURAMWidget(title: title, config: nil)
                try self.expect(widget.frame.minY == stack.frame.minY && widget.frame.height == stack.frame.height,
                                "The widget must share the two-row stack's height and vertical position")
                let initial = widget.frame.width
                for (cpu, ram) in [(nil, nil), (0.0, 0.01), (0.07, 0.5), (0.99, 1.0), (1.4, 0.995)] as [(Double?, Double?)] {
                    widget.setValue(cpu, for: "CPU")
                    widget.setValue(ram, for: "RAM")
                    self.drainUpdates()
                    self.draw(widget)
                    self.drainUpdates()
                    try self.expect(widget.frame.width == initial, "Two-digit values must never change the width (\(label), sign \(sign))")
                }
                widths["\(label) \(sign)"] = initial
            }
        }
        try self.expect(widths["full true"]! > widths["short true"]! && widths["short true"]! > widths["none true"]!,
                        "Shorter labels must take less space")
        try self.expect(widths["none true"]! > widths["none false"]!, "Hiding the percentage sign must save its width")

        let title = "CPU/RAM routing"
        Store.shared.set(key: "\(title)_cpu_ram_popupSelector", value: false)
        let widget = CPURAMWidget(title: title, config: nil)
        let top = NSPoint(x: 2, y: widget.bounds.maxY - 1)
        let bottom = NSPoint(x: 2, y: 1)
        try self.expect(widget.popupTarget(at: top)?.module == "CPU", "Without readings a click must still open the CPU popup")
        NotificationCenter.default.post(name: .moduleSummary, object: nil, userInfo: ["module": "CPU", "value": 0.3])
        try self.expect(widget.popupTarget(at: bottom)?.module == "CPU", "Without RAM readings the bottom row must fall back to CPU")
        NotificationCenter.default.post(name: .moduleSummary, object: nil, userInfo: ["module": "RAM", "value": 0.6])
        NotificationCenter.default.post(name: .moduleSummary, object: nil, userInfo: ["module": "GPU", "value": 0.9])
        try self.expect(widget.popupTarget(at: top)?.module == "CPU" && widget.popupTarget(at: bottom)?.module == "RAM",
                        "The top row must open CPU details and the bottom row RAM details")
        try self.expect(widget.popupTarget(at: top)?.switcher == nil, "The selector must stay off unless enabled")

        Store.shared.set(key: "CPU/RAM selector_cpu_ram_popupSelector", value: true)
        let selector = CPURAMWidget(title: "CPU/RAM selector", config: nil)
        selector.setValue(0.3, for: "CPU")
        try self.expect(selector.popupTarget(at: top)?.switcher == nil, "A selector with one available module must be hidden")
        selector.setValue(0.6, for: "RAM")
        try self.expect(selector.popupTarget(at: bottom)?.switcher == ["CPU", "RAM"], "The selector must offer both modules")
        NotificationCenter.default.post(name: .moduleSummary, object: nil, userInfo: ["module": "RAM"])
        try self.expect(selector.popupTarget(at: bottom)?.module == "CPU" && selector.popupTarget(at: bottom)?.switcher == nil,
                        "A disabled RAM module must drop out of the popup routing")
    }

    private static func testStackColumnProfile() throws {
        // The fixed widths fit every two-digit value of their columns, and
        // waste less than a point over the widest one.
        let font = NSFont.systemFont(ofSize: 9, weight: .light)
        let textWidth = { (text: String) in NSAttributedString(string: text, attributes: [.font: font]).size().width }
        let profile = StackColumnProfile.sensors
        for (column, units) in [["W", "%"], ["°"]].enumerated() {
            let widest = units.flatMap { unit in (0...99).map { textWidth("\($0)\(unit)") } }.max() ?? 0
            try self.expect(widest <= profile.textWidths[column] && profile.textWidths[column] - widest < 1,
                            "Column \(column) must fit its widest two-digit value (\(widest)pt) with less than a point spare")
        }

        var count = 0
        func widths(keys: [String], _ samples: [[String]], profile: StackColumnProfile? = .sensors, monospaced: Bool = false) -> [CGFloat] {
            count += 1
            let title = "Layout stack profile \(count)"
            Store.shared.set(key: "\(title)_sensors_mode", value: "twoRows")
            Store.shared.set(key: "\(title)_sensors_monospacedFont", value: monospaced)
            let widget = StackWidget(title: title, config: nil)
            widget.setColumnProfile(profile)
            return samples.map { values in
                widget.setValues(zip(keys, values).enumerated().map { i, pair in
                    var item = Stack_t(key: pair.0, value: pair.1)
                    item.index = i
                    return item
                })
                self.drainUpdates()
                self.draw(widget)
                self.drainUpdates()
                return widget.frame.width
            }
        }

        let keys = profile.keys
        let samples = [["3W", "0%", "26°", "33°"], ["46W", "44%", "48°", "48°"], ["10W", "31%", "28°", "40°"], ["9W", "99%", "71°", "98°"]]
        let metrics = WidgetMetrics.current.stack
        let expected = metrics.leading + metrics.trailing + metrics.columnGap
            + profile.textWidths.map { $0.rounded(.up) + metrics.columnPadding }.reduce(0, +)
        let fixed = widths(keys: keys, samples)
        try self.expect(fixed.allSatisfy { $0 == expected }, "The exact sensor set must keep its fixed width \(expected): \(fixed)")
        try self.expect(widths(keys: keys, [["100W", "44%", "48°", "48°"]])[0] > expected, "Larger values must still widen a fixed column")

        let swapped = [keys[1], keys[0], keys[2], keys[3]]
        try self.expect(widths(keys: swapped, samples) == widths(keys: swapped, samples, profile: nil),
                        "Another order must use the default sizing")
        try self.expect(widths(keys: Array(keys.prefix(3)), samples) == widths(keys: Array(keys.prefix(3)), samples, profile: nil),
                        "Another combination must use the default sizing")
        try self.expect(widths(keys: keys, samples, monospaced: true) == widths(keys: keys, samples, profile: nil, monospaced: true),
                        "The monospaced font must use the default sizing")
    }
}
