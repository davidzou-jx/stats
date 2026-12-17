//
//  main.swift
//  WidgetTuner
//
//  Live previews of the CPU/RAM, network and sensors two-row widgets as one
//  combined group, drawn by Kit itself, with their horizontal metrics
//  adjustable. Export copies the values as JSON to hardcode as the defaults
//  of WidgetMetrics (Kit/constants.swift) and the listed Stats settings.
//
//  Build and open with Tests/run-widget-tuner.sh.
//

import Cocoa
@testable import Kit

let statsDomain = "eu.exelban.Stats"

// MARK: - State

// Stats settings that change the group's horizontal layout. Keys are the
// Stats preference keys, so the export says exactly what to set.
struct TunerSettings: Codable, Equatable {
    var groupSpacing = "none"
    var cpuRamLabel = "full"
    var cpuRamPercentageSign = true
    var speedValueAlignment = "right"
    var stackAlignment = "left"
    var stackMonospacedFont = false

    enum CodingKeys: String, CodingKey {
        case groupSpacing = "CombinedModules_spacing"
        case cpuRamLabel = "CPU_cpu_ram_label"
        case cpuRamPercentageSign = "CPU_cpu_ram_percentageSign"
        case speedValueAlignment = "Network_speed_valueAlignment"
        case stackAlignment = "Sensors_sensors_alignment"
        case stackMonospacedFont = "Sensors_sensors_monospacedFont"
    }

    var spacing: CGFloat {
        get { CGFloat(Int(self.groupSpacing) ?? 0) }
        set { self.groupSpacing = newValue < 1 ? "none" : String(Int(newValue)) }
    }

    // What Stats runs with now.
    static func fromStats() -> TunerSettings {
        func read<T>(_ key: CodingKeys) -> T? {
            CFPreferencesCopyAppValue(key.rawValue as CFString, statsDomain as CFString) as? T
        }
        var settings = TunerSettings()
        settings.groupSpacing = read(.groupSpacing) ?? settings.groupSpacing
        settings.cpuRamLabel = read(.cpuRamLabel) ?? settings.cpuRamLabel
        settings.cpuRamPercentageSign = read(.cpuRamPercentageSign) ?? settings.cpuRamPercentageSign
        settings.speedValueAlignment = read(.speedValueAlignment) ?? settings.speedValueAlignment
        settings.stackAlignment = read(.stackAlignment) ?? settings.stackAlignment
        settings.stackMonospacedFont = read(.stackMonospacedFont) ?? settings.stackMonospacedFont
        return settings
    }

    func apply() {
        Store.shared.set(key: CodingKeys.groupSpacing.rawValue, value: self.groupSpacing)
        Store.shared.set(key: CodingKeys.cpuRamLabel.rawValue, value: self.cpuRamLabel)
        Store.shared.set(key: CodingKeys.cpuRamPercentageSign.rawValue, value: self.cpuRamPercentageSign)
        Store.shared.set(key: CodingKeys.speedValueAlignment.rawValue, value: self.speedValueAlignment)
        Store.shared.set(key: CodingKeys.stackAlignment.rawValue, value: self.stackAlignment)
        Store.shared.set(key: CodingKeys.stackMonospacedFont.rawValue, value: self.stackMonospacedFont)
    }
}

struct TunerState: Codable, Equatable {
    var metrics = WidgetMetrics()
    var settings = TunerSettings.fromStats()

    private static let storeKey = "WidgetTunerState"

    static func load() -> TunerState {
        guard let data = UserDefaults.standard.data(forKey: storeKey),
              let state = try? JSONDecoder().decode(TunerState.self, from: data) else { return TunerState() }
        return state
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: TunerState.storeKey)
    }

    var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(data: (try? encoder.encode(self)) ?? Data(), encoding: .utf8) ?? ""
    }

    static func decode(_ json: String) -> TunerState? {
        try? JSONDecoder().decode(TunerState.self, from: Data(json.utf8))
    }
}

// The preview widgets read Stats' own settings (icons, units, colours, sensor
// layout), copied into this app's preferences before Kit's store loads them.
func importStatsPreferences() {
    guard let keys = CFPreferencesCopyKeyList(statsDomain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] else { return }
    let prefixes = ["CPU_", "RAM_", "Network_", "Sensors_", "CombinedModules_"]
    for key in keys where prefixes.contains(where: { key.hasPrefix($0) }) {
        if let value = CFPreferencesCopyAppValue(key as CFString, statsDomain as CFString) {
            UserDefaults.standard.set(value, forKey: key)
        }
    }
}

// MARK: - Samples

struct Sample {
    let name: String
    let cpu: Double
    let ram: Double
    let input: Int64
    let output: Int64
    let sensors: [String]
}

// Sensor values follow the Sensors stack order: system power, fan, Ts0P, CPU.
let sensorKeys = StackColumnProfile.sensors.keys
let samples: [Sample] = [
    Sample(name: "Screenshot", cpu: 0.14, ram: 0.78, input: 200_000, output: 36_000, sensors: ["10W", "31%", "28°", "40°"]),
    Sample(name: "Idle", cpu: 0.03, ram: 0.41, input: 0, output: 0, sensors: ["3W", "0%", "26°", "33°"]),
    Sample(name: "Tenths", cpu: 0.09, ram: 0.6, input: 5_500, output: 880_000, sensors: ["9W", "55%", "45°", "62°"]),
    Sample(name: "Busy", cpu: 1, ram: 0.99, input: 8_947_141, output: 99_400, sensors: ["48W", "99%", "71°", "98°"]),
    Sample(name: "Mixed", cpu: 0.47, ram: 0.11, input: 1_500_000_000, output: 15_700, sensors: ["21W", "74%", "52°", "58°"]),
    Sample(name: "Widest", cpu: 0.44, ram: 0.48, input: 4_400_000, output: 48_000, sensors: ["46W", "44%", "48°", "48°"]),
]

let widgetNames = ["CPU/RAM", "Network", "Sensors"]
let widgetColors: [NSColor] = [.systemGreen, .systemBlue, .systemOrange]

// MARK: - Rendering

enum Background: Int {
    case dark, light

    var color: NSColor {
        self == .dark ? NSColor(srgbRed: 0.17, green: 0.16, blue: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)
    }
    var appearance: NSAppearance {
        NSAppearance(named: self == .dark ? .darkAqua : .aqua)!
    }
}

struct RenderedGroup {
    let image: NSImage
    let size: NSSize
    let scale: CGFloat
    let frames: [NSRect]
}

func emptyBitmap(_ size: NSSize, scale: CGFloat) -> NSBitmapImageRep {
    let pixelsWide = max(1, Int((size.width * scale).rounded(.up)))
    let pixelsHigh = max(1, Int((size.height * scale).rounded(.up)))
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixelsWide, pixelsHigh: pixelsHigh,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    rep.size = NSSize(width: CGFloat(pixelsWide) / scale, height: CGFloat(pixelsHigh) / scale)
    return rep
}

func drawing(into rep: NSBitmapImageRep, _ body: (NSGraphicsContext) -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    body(context)
    NSGraphicsContext.restoreGraphicsState()
}

// Widgets clear their own bounds before drawing (the menu bar shows through),
// so draw them on a transparent layer and lay that over the bar colour.
func bitmap(of view: NSView, scale: CGFloat, background: NSColor, appearance: NSAppearance) -> NSBitmapImageRep {
    let layer = emptyBitmap(view.bounds.size, scale: scale)
    drawing(into: layer) { context in
        appearance.performAsCurrentDrawingAppearance {
            view.displayIgnoringOpacity(view.bounds, in: context)
        }
    }
    let rep = emptyBitmap(view.bounds.size, scale: scale)
    drawing(into: rep) { _ in
        background.setFill()
        NSRect(origin: .zero, size: rep.size).fill()
        layer.draw(in: NSRect(origin: .zero, size: rep.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
    }
    return rep
}

let speedConfig: NSDictionary = [
    "Symbols": ["Input": "D", "Output": "U"],
    "Words": ["Input": "Download speed", "Output": "Upload speed"],
]

// Widgets read their settings when created, so every change builds new ones.
func makeWidgets(_ sample: Sample, index: Int) -> [WidgetWrapper] {
    let cpuRam = CPURAMWidget(title: "CPU", config: nil)
    cpuRam.setValue(sample.cpu, for: CPURAMWidget.topModule)
    cpuRam.setValue(sample.ram, for: CPURAMWidget.bottomModule)

    let speed = SpeedWidget(title: "Network", config: speedConfig)
    speed.setValue(input: sample.input, output: sample.output)

    let stack = StackWidget(title: "Sensors", config: nil)
    stack.setColumnProfile(.sensors)
    let values = sample.sensors.enumerated().map { i, value -> Stack_t in
        var item = Stack_t(key: sensorKeys[i], value: value)
        item.index = i
        return item
    }
    stack.setValues(values)

    return [cpuRam, speed, stack]
}

// Stats has no main menu, so Constants.Widget.height falls back to 22 there
// and two-row widgets get 9pt rows. Here macOS may supply a main menu with
// the real menu bar height, so use Stats' geometry rather than the constant.
let statsBarHeight: CGFloat = 22

// Lay the widgets out like a combined group: each at its own width, `spacing` apart.
func renderGroup(_ widgets: [WidgetWrapper], spacing: CGFloat, background: Background, scale: CGFloat) -> RenderedGroup {
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: statsBarHeight))
    container.appearance = background.appearance
    for widget in widgets {
        container.addSubview(widget)
        widget.frame = NSRect(
            x: 0, y: Constants.Widget.margin.y,
            width: widget.frame.width, height: statsBarHeight - 2 * Constants.Widget.margin.y
        )
        // Drawing sets the widget's width; the menu bar applies it asynchronously.
        _ = bitmap(of: widget, scale: scale, background: .clear, appearance: background.appearance)
        widget.setFrameSize(NSSize(width: widget.shadowSize.width, height: widget.frame.height))
    }
    var x: CGFloat = 0
    var frames: [NSRect] = []
    for (i, widget) in widgets.enumerated() {
        if i != 0 { x += spacing }
        widget.setFrameOrigin(NSPoint(x: x, y: widget.frame.minY))
        frames.append(widget.frame)
        x += widget.frame.width
    }
    container.setFrameSize(NSSize(width: x, height: statsBarHeight))
    let rep = bitmap(of: container, scale: scale, background: background.color, appearance: background.appearance)
    let image = NSImage(size: rep.size)
    image.addRepresentation(rep)
    return RenderedGroup(image: image, size: rep.size, scale: scale, frames: frames)
}

// MARK: - Views

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class ZoomView: NSView {
    var group: RenderedGroup? { didSet { self.update() } }
    var zoom: CGFloat = 4 { didSet { self.update() } }
    var showFrames = true { didSet { self.needsDisplay = true } }
    var showGrid = false { didSet { self.needsDisplay = true } }

    override var intrinsicContentSize: NSSize {
        guard let group = self.group else { return NSSize(width: 10, height: 10) }
        return NSSize(width: group.size.width * self.zoom, height: group.size.height * self.zoom)
    }

    private func update() {
        self.invalidateIntrinsicContentSize()
        self.needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let group = self.group, let context = NSGraphicsContext.current else { return }
        let zoom = self.zoom
        context.imageInterpolation = .none
        group.image.draw(
            in: NSRect(x: 0, y: 0, width: group.size.width * zoom, height: group.size.height * zoom),
            from: .zero, operation: .copy, fraction: 1, respectFlipped: true,
            hints: [.interpolation: NSNumber(value: NSImageInterpolation.none.rawValue)]
        )

        if self.showGrid {
            let pixel = zoom / group.scale
            let path = NSBezierPath()
            var x: CGFloat = 0
            var i = 0
            while x <= group.size.width * zoom {
                if i % Int(group.scale) == 0 || pixel >= 4 {
                    path.move(to: NSPoint(x: x + 0.25, y: 0))
                    path.line(to: NSPoint(x: x + 0.25, y: group.size.height * zoom))
                }
                x += pixel
                i += 1
            }
            path.lineWidth = 0.5
            NSColor(white: 0.5, alpha: 0.25).setStroke()
            path.stroke()
        }

        if self.showFrames {
            for (i, frame) in group.frames.enumerated() {
                let rect = NSRect(x: frame.minX * zoom, y: frame.minY * zoom, width: frame.width * zoom, height: frame.height * zoom)
                let path = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
                path.lineWidth = 1
                widgetColors[i % widgetColors.count].withAlphaComponent(0.85).setStroke()
                path.stroke()
            }
        }
    }
}

final class SampleRow {
    let caption = NSTextField(labelWithString: "")
    let actual = NSImageView()
    let zoomed = ZoomView()
    let view: NSStackView

    init() {
        self.caption.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        self.caption.textColor = .secondaryLabelColor
        self.actual.imageScaling = .scaleNone
        self.actual.imageAlignment = .alignLeft
        self.view = NSStackView(views: [self.caption, self.actual, self.zoomed])
        self.view.orientation = .vertical
        self.view.alignment = .leading
        self.view.spacing = 6
    }
}

final class Action: NSObject {
    let handler: (NSControl) -> Void
    init(_ handler: @escaping (NSControl) -> Void) { self.handler = handler }
    @objc func fire(_ sender: NSControl) { self.handler(sender) }
}

func format(_ value: CGFloat) -> String {
    String(format: "%g", Double(value))
}

// MARK: - Controller

final class TunerController: NSObject, NSApplicationDelegate {
    private var state: TunerState
    private let snapshotPath: String?
    private var window: NSWindow!
    private var rows: [SampleRow] = []
    private var refreshers: [() -> Void] = []
    private var actions: [Action] = []
    private var generation = 0

    private var zoom: CGFloat = 4
    private var showFrames = true
    private var showGrid = false
    private var background: Background = .dark

    private let status = NSTextField(wrappingLabelWithString: "")
    private var exportURL: URL {
        Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("widget-metrics.json")
    }
    private var appDefaults: TunerState {
        TunerState(metrics: WidgetMetrics(), settings: TunerSettings.fromStats())
    }

    init(snapshotPath: String?, state: TunerState?) {
        self.snapshotPath = snapshotPath
        self.state = state ?? (snapshotPath == nil ? TunerState.load() : TunerState())
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        self.installMainMenu()
        self.buildWindow()
        self.render()
        if self.snapshotPath == nil {
            self.window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func installMainMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        appItem.submenu?.addItem(withTitle: "Quit Widget Tuner", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        menu.addItem(editItem)
        let windowItem = NSMenuItem()
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = window
        menu.addItem(windowItem)
        NSApp.mainMenu = menu
    }

    // MARK: Changes

    private func changed() {
        if self.snapshotPath == nil { self.state.save() }
        self.refreshers.forEach { $0() }
        self.render()
    }

    private func render() {
        WidgetMetrics.current = self.state.metrics
        self.state.settings.apply()
        self.generation += 1
        let generation = self.generation
        let built = samples.enumerated().map { makeWidgets($1, index: $0) }
        // The stack widget takes its values on the next main-queue turn.
        DispatchQueue.main.async {
            guard generation == self.generation else { return }
            let scale = NSScreen.main?.backingScaleFactor ?? 2
            for (i, widgets) in built.enumerated() {
                let group = renderGroup(widgets, spacing: self.state.settings.spacing, background: self.background, scale: scale)
                let row = self.rows[i]
                row.actual.image = group.image
                row.zoomed.group = group
                row.zoomed.zoom = self.zoom
                row.zoomed.showFrames = self.showFrames
                row.zoomed.showGrid = self.showGrid
                let parts = zip(widgetNames, group.frames).map { "\($0) \(format($1.width))" }
                let spacing = self.state.settings.spacing
                let gap = spacing > 0 ? " + \(format(spacing)) + " : " + "
                row.caption.stringValue = "\(i + 1). \(samples[i].name):  " + parts.joined(separator: gap) + "  = \(format(group.size.width)) pt"
                if let path = self.snapshotPath, let rep = group.image.representations.first as? NSBitmapImageRep {
                    let url = URL(fileURLWithPath: path).deletingPathExtension().appendingPathExtension("group\(i + 1).png")
                    try? rep.representation(using: .png, properties: [:])?.write(to: url)
                }
            }
            if let path = self.snapshotPath { self.snapshot(path) }
        }
    }

    private func snapshot(_ path: String) {
        guard let view = self.window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print(self.state.json)
        print(self.rows.map { $0.caption.stringValue }.joined(separator: "\n"))
        NSApp.terminate(nil)
    }

    // MARK: Window

    private func buildWindow() {
        self.window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 860),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        self.window.title = "Widget horizontal tuner"
        self.window.isReleasedWhenClosed = false
        self.window.center()
        self.window.setFrameAutosaveName("WidgetTuner")

        let previews = self.buildPreviews()
        let controls = self.buildControls()
        let root = NSStackView(views: [previews, controls])
        root.orientation = .horizontal
        root.spacing = 0
        root.distribution = .fill
        root.setHuggingPriority(.defaultLow, for: .horizontal)
        controls.widthAnchor.constraint(equalToConstant: 380).isActive = true
        self.window.contentView = root
    }

    private func bind(_ control: NSControl, _ handler: @escaping (NSControl) -> Void) {
        let action = Action(handler)
        self.actions.append(action)
        control.target = action
        control.action = #selector(Action.fire(_:))
    }

    private func scroll(_ document: NSView, fillWidth: Bool) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = !fillWidth
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let container = FlippedView()
        container.translatesAutoresizingMaskIntoConstraints = false
        document.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(document)
        scroll.documentView = container
        let clip = scroll.contentView
        NSLayoutConstraint.activate([
            document.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            document.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            document.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            document.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
            container.topAnchor.constraint(equalTo: clip.topAnchor),
            container.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
        ])
        if fillWidth {
            container.widthAnchor.constraint(equalTo: clip.widthAnchor).isActive = true
        } else {
            container.widthAnchor.constraint(greaterThanOrEqualTo: clip.widthAnchor).isActive = true
        }
        container.heightAnchor.constraint(greaterThanOrEqualTo: clip.heightAnchor).isActive = true
        return scroll
    }

    private func buildPreviews() -> NSView {
        let zoomControl = NSSegmentedControl(labels: ["2×", "3×", "4×", "6×", "8×"], trackingMode: .selectOne, target: nil, action: nil)
        let zooms: [CGFloat] = [2, 3, 4, 6, 8]
        zoomControl.selectedSegment = zooms.firstIndex(of: self.zoom) ?? 2
        self.bind(zoomControl) { [unowned self] control in
            self.zoom = zooms[(control as! NSSegmentedControl).selectedSegment]
            self.rows.forEach { $0.zoomed.zoom = self.zoom }
        }
        let frames = NSButton(checkboxWithTitle: "Widget frames", target: nil, action: nil)
        frames.state = self.showFrames ? .on : .off
        self.bind(frames) { [unowned self] control in
            self.showFrames = (control as! NSButton).state == .on
            self.rows.forEach { $0.zoomed.showFrames = self.showFrames }
        }
        let grid = NSButton(checkboxWithTitle: "Pixel grid", target: nil, action: nil)
        grid.state = self.showGrid ? .on : .off
        self.bind(grid) { [unowned self] control in
            self.showGrid = (control as! NSButton).state == .on
            self.rows.forEach { $0.zoomed.showGrid = self.showGrid }
        }
        let backgroundControl = NSSegmentedControl(labels: ["Dark", "Light"], trackingMode: .selectOne, target: nil, action: nil)
        backgroundControl.selectedSegment = self.background.rawValue
        self.bind(backgroundControl) { [unowned self] control in
            self.background = Background(rawValue: (control as! NSSegmentedControl).selectedSegment) ?? .dark
            self.render()
        }
        let toolbar = NSStackView(views: [NSTextField(labelWithString: "Zoom"), zoomControl, frames, grid, backgroundControl])
        toolbar.spacing = 12

        let legend = NSTextField(wrappingLabelWithString:
            "Each sample is the group as Stats draws it, at actual size and zoomed. Frames: green CPU/RAM, blue Network, orange Sensors. " +
            "Sensors columns stretch to their widest value over time in Stats; here each sample is measured on its own.")
        legend.textColor = .secondaryLabelColor
        legend.font = .systemFont(ofSize: 11)
        legend.preferredMaxLayoutWidth = 700

        let stack = NSStackView(views: [toolbar, legend])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        for _ in samples {
            let row = SampleRow()
            self.rows.append(row)
            stack.addArrangedSubview(row.view)
        }
        stack.setCustomSpacing(20, after: legend)
        return self.scroll(stack, fillWidth: false)
    }

    // MARK: Controls

    private func header(_ title: String, _ note: String? = nil) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .boldSystemFont(ofSize: 13)
        label.identifier = NSUserInterfaceItemIdentifier("header")
        guard let note else { return label }
        let detail = NSTextField(wrappingLabelWithString: note)
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        detail.preferredMaxLayoutWidth = 340
        let stack = NSStackView(views: [label, detail])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.identifier = NSUserInterfaceItemIdentifier("header")
        return stack
    }

    private func titleLabel(_ title: String, _ help: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.toolTip = help
        label.widthAnchor.constraint(equalToConstant: 128).isActive = true
        return label
    }

    // Labels turn the accent colour while a value differs from the app's.
    private func mark<T: Equatable>(_ label: NSTextField, _ keyPath: KeyPath<TunerState, T>) {
        label.textColor = self.state[keyPath: keyPath] == self.appDefaults[keyPath: keyPath] ? .labelColor : .controlAccentColor
    }

    private func number(_ title: String, _ help: String, _ keyPath: WritableKeyPath<TunerState, CGFloat>, _ range: ClosedRange<Double>, step: Double = 0.5) -> NSView {
        let label = self.titleLabel(title, help)
        let slider = NSSlider(value: 0, minValue: range.lowerBound, maxValue: range.upperBound, target: nil, action: nil)
        slider.isContinuous = true
        slider.controlSize = .small
        let field = NSTextField(string: "")
        field.alignment = .right
        field.widthAnchor.constraint(equalToConstant: 44).isActive = true
        let stepper = NSStepper()
        stepper.minValue = range.lowerBound
        stepper.maxValue = range.upperBound
        stepper.increment = step
        stepper.valueWraps = false
        stepper.autorepeat = true

        let refresh = { [unowned self] in
            let value = Double(self.state[keyPath: keyPath])
            slider.doubleValue = value
            stepper.doubleValue = value
            field.stringValue = format(CGFloat(value))
            self.mark(label, keyPath)
        }
        let apply = { [unowned self] (value: Double) in
            let snapped = min(range.upperBound, max(range.lowerBound, (value / step).rounded() * step))
            guard CGFloat(snapped) != self.state[keyPath: keyPath] else { refresh(); return }
            self.state[keyPath: keyPath] = CGFloat(snapped)
            self.changed()
        }
        self.bind(slider) { apply($0.doubleValue) }
        self.bind(stepper) { apply($0.doubleValue) }
        self.bind(field) { control in
            if let value = Double(control.stringValue.trimmingCharacters(in: .whitespaces)) { apply(value) } else { refresh() }
        }
        self.refreshers.append(refresh)
        refresh()

        let row = NSStackView(views: [label, slider, field, stepper])
        row.spacing = 6
        return row
    }

    private func choice(_ title: String, _ help: String, _ keyPath: WritableKeyPath<TunerState, String>, _ options: [(key: String, label: String)]) -> NSView {
        let label = self.titleLabel(title, help)
        let control = NSSegmentedControl(labels: options.map { $0.label }, trackingMode: .selectOne, target: nil, action: nil)
        control.controlSize = .small
        let refresh = { [unowned self] in
            control.selectedSegment = options.firstIndex(where: { $0.key == self.state[keyPath: keyPath] }) ?? -1
            self.mark(label, keyPath)
        }
        self.bind(control) { [unowned self] sender in
            let index = (sender as! NSSegmentedControl).selectedSegment
            guard options.indices.contains(index) else { return }
            self.state[keyPath: keyPath] = options[index].key
            self.changed()
        }
        self.refreshers.append(refresh)
        refresh()
        let row = NSStackView(views: [label, control])
        row.spacing = 6
        return row
    }

    private func toggle(_ title: String, _ help: String, _ keyPath: WritableKeyPath<TunerState, Bool>) -> NSView {
        let label = self.titleLabel(title, help)
        let control = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        let refresh = { [unowned self] in
            control.state = self.state[keyPath: keyPath] ? .on : .off
            self.mark(label, keyPath)
        }
        self.bind(control) { [unowned self] sender in
            self.state[keyPath: keyPath] = (sender as! NSButton).state == .on
            self.changed()
        }
        self.refreshers.append(refresh)
        refresh()
        let row = NSStackView(views: [label, control])
        row.spacing = 6
        return row
    }

    private func buildControls() -> NSView {
        let alignments: [(key: String, label: String)] = [("left", "Left"), ("center", "Center"), ("right", "Right")]
        let views: [NSView] = [
            self.header("Group", "Settings are Stats preferences; the rest are code constants. Blue labels differ from the app."),
            self.number("Module spacing", "Settings › Combined modules spacing (CombinedModules_spacing), whole points.", \.settings.spacing, 0...8, step: 1),

            self.header("CPU/RAM"),
            self.choice("Label", "Widget setting (CPU_cpu_ram_label).", \.settings.cpuRamLabel, [("full", "CPU/RAM"), ("short", "C/R"), ("none", "None")]),
            self.toggle("Percent sign", "Widget setting (CPU_cpu_ram_percentageSign).", \.settings.cpuRamPercentageSign),
            self.number("Leading", "Space before the labels.", \.metrics.cpuRam.leading, 0...8),
            self.number("Label gap", "From the label column to the value column.", \.metrics.cpuRam.labelGap, 0...10),
            self.number("Trailing", "Space after the values.", \.metrics.cpuRam.trailing, 0...8),
            self.choice("Label align", "C and R are different widths; this places them in their shared column.", \.metrics.cpuRam.labelAlignment, alignments),
            self.choice("Value align", "Within the 99% column.", \.metrics.cpuRam.valueAlignment, alignments),

            self.header("Network"),
            self.number("Leading", "Space before the arrows.", \.metrics.speed.leading, 0...8),
            self.number("Arrow x", "Arrow shaft centre from the leading edge. The arrowheads reach about 2.5pt either side.", \.metrics.speed.arrowX, 2...12),
            self.number("Text x", "Where the values start, from the leading edge.", \.metrics.speed.textX, 4...20),
            self.number("Unit gap", "Between the number and its unit letter.", \.metrics.speed.unitGap, 0...4),
            self.number("Trailing", "Space after the values.", \.metrics.speed.trailing, 0...8),
            self.choice("Value align", "Widget setting (Network_speed_valueAlignment). Right keeps the unit letters in one column.", \.settings.speedValueAlignment, alignments),

            self.header("Sensors"),
            self.number("Leading", "Space before the first column.", \.metrics.stack.leading, 0...8),
            self.number("Column gap", "Between columns.", \.metrics.stack.columnGap, 0...10),
            self.number("Column padding", "Added to each column's text width.", \.metrics.stack.columnPadding, 0...6),
            self.number("Min column", "Narrowest text width a column reserves. Your exact sensor set uses fixed widths instead, so this only affects other sets.", \.metrics.stack.minimumColumnWidth, 0...32),
            self.number("Trailing", "Space after the last column.", \.metrics.stack.trailing, 0...8),
            self.choice("Alignment", "Widget setting (Sensors_sensors_alignment).", \.settings.stackAlignment, alignments),
            self.toggle("Monospaced", "Widget setting (Sensors_sensors_monospacedFont).", \.settings.stackMonospacedFont),

            self.buildButtons(),
            self.status,
        ]
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        // Room above each section header and above the buttons.
        for (i, view) in views.enumerated() where i > 0 && (view.identifier?.rawValue == "header" || view === views[views.count - 2]) {
            stack.setCustomSpacing(22, after: views[i - 1])
        }
        self.status.font = .systemFont(ofSize: 11)
        self.status.textColor = .secondaryLabelColor
        self.status.preferredMaxLayoutWidth = 340
        self.status.isSelectable = true

        let background = NSVisualEffectView()
        background.material = .sidebar
        background.blendingMode = .behindWindow
        let scroll = self.scroll(stack, fillWidth: true)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: background.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: background.trailingAnchor),
        ])
        return background
    }

    private func buildButtons() -> NSView {
        let export = NSButton(title: "Export", target: nil, action: nil)
        export.bezelColor = .controlAccentColor
        export.keyEquivalent = "\r"
        self.bind(export) { [unowned self] _ in self.export() }
        let importButton = NSButton(title: "Import from clipboard", target: nil, action: nil)
        self.bind(importButton) { [unowned self] _ in self.importFromClipboard() }
        let reset = NSButton(title: "Reset to app", target: nil, action: nil)
        self.bind(reset) { [unowned self] _ in
            self.state = self.appDefaults
            self.changed()
            self.status.stringValue = "Reset to the values Stats uses now."
        }
        let row = NSStackView(views: [export, importButton, reset])
        row.spacing = 8
        return row
    }

    private func export() {
        let json = self.state.json
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(json, forType: .string)
        do {
            try json.write(to: self.exportURL, atomically: true, encoding: .utf8)
            self.status.stringValue = "Copied to the clipboard and saved to \(self.exportURL.path)"
        } catch {
            self.status.stringValue = "Copied to the clipboard. Saving failed: \(error.localizedDescription)"
        }
    }

    private func importFromClipboard() {
        guard let json = NSPasteboard.general.string(forType: .string), let state = TunerState.decode(json) else {
            self.status.stringValue = "The clipboard doesn't hold an export from this tuner."
            return
        }
        self.state = state
        self.changed()
        self.status.stringValue = "Imported from the clipboard."
    }
}

// MARK: - Entry

@main
struct WidgetTuner {
    static func main() {
        let arguments = CommandLine.arguments
        func value(_ flag: String) -> String? {
            guard let i = arguments.firstIndex(of: flag), arguments.indices.contains(i + 1) else { return nil }
            return arguments[i + 1]
        }
        let state = value("--state").flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }.flatMap(TunerState.decode)

        importStatsPreferences()
        let app = NSApplication.shared
        app.setActivationPolicy(value("--snapshot") == nil ? .regular : .prohibited)
        let controller = TunerController(snapshotPath: value("--snapshot"), state: state)
        app.delegate = controller
        app.run()
    }
}
