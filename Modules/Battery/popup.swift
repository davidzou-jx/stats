//
//  popup.swift
//  Battery
//
//  Created by Serhiy Mytrovtsiy on 06/06/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa
import Kit

internal class Popup: PopupWrapper {
    private lazy var chartDuration = ChartHistoryDuration(key: "\(self.title)_chartHistory", defaultValue: 600)
    private lazy var chartHistory = BatteryChartData(duration: self.chartDuration.seconds)
    
    private var dashboardBatteryView: BatteryView? = nil
    private var dashboardBatteryStatus: NSTextField? = nil
    private var levelField: NSTextField? = nil
    private var chart: BatteryChartView? = nil
    
    private var sourceField: NSTextField? = nil
    private var timeLabelField: NSTextField? = nil
    private var timeField: NSTextField? = nil
    private var energyModeView: EnergyModeView? = nil
    private var lastBatteryPowered: Bool? = nil
    private var powerField: NSTextField? = nil
    private var currentField: NSTextField? = nil
    private var voltageField: NSTextField? = nil
    
    private var batterySection: NSView? = nil
    private var barView: BarChartView? = nil
    private var maxCapacityField: NSTextField? = nil
    private var designedCapacityField: NSTextField? = nil
    private var healthField: NSTextField? = nil
    private var cyclesField: NSTextField? = nil
    private var temperatureField: NSTextField? = nil
    
    private var adapterView: NSView? = nil
    private var chargingStateField: ValueField? = nil
    private var adapterPowerField: NSTextField? = nil
    private var adapterCurrentField: NSTextField? = nil
    private var adapterVoltageField: NSTextField? = nil
    
    private var processesView: NSView? = nil
    private var processes: ProcessesView? = nil
    private let processesCache = PopupCache<[TopProcess]>()
    
    private let usageCache = PopupCache<Battery_Usage>()
    
    private var numberOfProcesses: Int {
        Store.shared.int(key: "\(self.title)_processes", defaultValue: 8)
    }
    private var processesHeight: CGFloat {
        (Constants.Popup.processHeight*CGFloat(self.numberOfProcesses)) + (self.numberOfProcesses == 0 ? 0 : Constants.Popup.separatorHeight + 22)
    }
    private var timeFormat: String {
        Store.shared.string(key: "\(self.title)_timeFormat", defaultValue: "short")
    }
    
    public init(_ module: ModuleType) {
        super.init(module, frame: NSRect(x: 0, y: 0, width: Constants.Popup.width, height: 0))
        
        self.spacing = 0
        self.orientation = .vertical
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func loadContent() {
        self.addSection(self.initDashboard())
        self.addSection(self.initChart())
        self.addSection(self.initDetails())
        self.addSection(self.initEnergyMode())
        self.addSection(self.initBattery())
        self.addSection(self.initProcesses())
        
        self.resizeToFitContent()
    }
    
    public override func unloadContent() {
        self.dashboardBatteryView = nil
        self.dashboardBatteryStatus = nil
        self.levelField = nil
        self.chart = nil
        self.sourceField = nil
        self.timeLabelField = nil
        self.timeField = nil
        self.energyModeView = nil
        self.lastBatteryPowered = nil
        self.powerField = nil
        self.currentField = nil
        self.voltageField = nil
        self.batterySection = nil
        self.barView = nil
        self.maxCapacityField = nil
        self.designedCapacityField = nil
        self.healthField = nil
        self.cyclesField = nil
        self.temperatureField = nil
        self.adapterView = nil
        self.chargingStateField = nil
        self.adapterPowerField = nil
        self.adapterCurrentField = nil
        self.adapterVoltageField = nil
        self.processesView = nil
        self.processes = nil
    }
    
    public override func appear() {
        self.replay(self.processesCache, render: self.renderProcesses)
        self.replay(self.usageCache, render: self.renderUsage)
        self.chart?.display()
        self.energyModeView?.refresh()
    }
    
    public override func disappear() {
        self.processes?.setLock(false)
    }
    
    // MARK: - Views
    
    private func initDashboard() -> NSView {
        let view: NSStackView = NSStackView(frame: NSRect(x: 0, y: 0, width: self.frame.width, height: Constants.Popup.dashboardHeight))
        view.heightAnchor.constraint(equalToConstant: view.bounds.height).isActive = true
        view.orientation = .horizontal
        view.alignment = .centerY
        view.distribution = .fillEqually
        view.spacing = Constants.Popup.margins
        view.edgeInsets = .init(top: Constants.Popup.margins, left: Constants.Popup.margins, bottom: Constants.Popup.margins, right: Constants.Popup.margins)
        
        let batteryView = BatteryView()
        batteryView.heightAnchor.constraint(equalTo: batteryView.widthAnchor, multiplier: 0.85 * 60/130).isActive = true
        batteryView.setEnergyTint(EnergyModeMonitor.shared.snapshot?.current?.batteryTint)
        self.dashboardBatteryView = batteryView
        
        let information = NSStackView()
        information.orientation = .vertical
        information.alignment = .centerX
        information.spacing = Constants.Popup.spacing
        
        let level = NSTextField(labelWithString: "—")
        level.alignment = .center
        level.font = .systemFont(ofSize: 24, weight: .semibold)
        information.addArrangedSubview(level)
        self.levelField = level
        
        let status = NSTextField(wrappingLabelWithString: localizedString("Unknown"))
        status.alignment = .center
        status.font = .systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor
        information.addArrangedSubview(status)
        status.widthAnchor.constraint(equalTo: information.widthAnchor).isActive = true
        self.dashboardBatteryStatus = status
        
        view.addArrangedSubview(batteryView)
        view.addArrangedSubview(information)
        
        return view
    }
    
    private func initChart() -> NSView {
        let view = NSStackView(frame: NSRect(x: 0, y: 0, width: self.frame.width, height: 0))
        view.orientation = .vertical
        view.spacing = 0
        view.addArrangedSubview(SeparatorView(label: localizedString("Usage history")))
        
        let chart = BatteryChartView(frame: NSRect(x: 0, y: 0, width: self.frame.width, height: 90), history: self.chartHistory)
        chart.heightAnchor.constraint(equalToConstant: chart.frame.height).isActive = true
        view.addArrangedSubview(chart)
        chart.widthAnchor.constraint(equalTo: view.widthAnchor).isActive = true
        self.chart = chart
        
        return view
    }
    
    private func initDetails() -> NSView {
        let view = NSStackView(frame: NSRect(x: 0, y: 0, width: self.frame.width, height: 0))
        view.orientation = .vertical
        view.spacing = 0
        view.addArrangedSubview(SeparatorView(label: localizedString("Details")))
        
        self.sourceField = popupRow(view, title: "\(localizedString("Source")):", value: localizedString("Unknown")).1
        
        let time = popupRow(view, title: "\(localizedString("Time to discharge")):", value: localizedString("Unknown"))
        self.timeLabelField = time.0
        self.timeField = time.1
        
        return view
    }
    
    private func initEnergyMode() -> NSView {
        let view = NSStackView(frame: NSRect(x: 0, y: 0, width: self.frame.width, height: 0))
        view.orientation = .vertical
        view.spacing = 0
        view.addArrangedSubview(SeparatorView(label: localizedString("Energy mode")))
        
        let energyMode = EnergyModeView(width: self.frame.width)
        energyMode.sizeChanged = { [weak self] in self?.resizeToFitContent() }
        view.addArrangedSubview(energyMode)
        energyMode.widthAnchor.constraint(equalTo: view.widthAnchor).isActive = true
        self.energyModeView = energyMode
        
        return view
    }
    
    private func initBattery() -> NSView {
        let view = NSStackView(frame: NSRect(x: 0, y: 0, width: self.frame.width, height: 0))
        view.orientation = .vertical
        view.spacing = 0
        view.addArrangedSubview(SeparatorView(label: localizedString("Battery")))
        
        let health: NSStackView = {
            let view = NSStackView()
            view.orientation = .vertical
            view.spacing = 8
            view.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 10, right: 0)
            
            let capacity: NSStackView = {
                let rows = NSStackView()
                rows.orientation = .vertical
                rows.spacing = 3
                rows.distribution = .fill
                
                let labels: NSStackView = {
                    let row = NSStackView()
                    row.orientation = .horizontal
                    row.distribution = .fill
                    row.spacing = 0
                    
                    let max = LabelField(localizedString("Max capacity"), size: 10)
                    max.textColor = .tertiaryLabelColor
                    let designed = LabelField(localizedString("Designed capacity"), size: 10)
                    designed.textColor = .tertiaryLabelColor
                    designed.alignment = .right
                    
                    row.addArrangedSubview(max)
                    row.addArrangedSubview(NSView())
                    row.addArrangedSubview(designed)
                    
                    return row
                }()
                
                let values: NSStackView = {
                    let row = NSStackView()
                    row.orientation = .horizontal
                    row.distribution = .fill
                    row.spacing = 0
                    
                    let max = ValueField("0 mAh", size: 12)
                    max.alignment = .natural
                    let designed = ValueField("0 mAh", size: 12)
                    designed.alignment = .right
                    
                    self.maxCapacityField = max
                    self.designedCapacityField = designed
                    
                    row.addArrangedSubview(max)
                    row.addArrangedSubview(NSView())
                    row.addArrangedSubview(designed)
                    
                    return row
                }()
                
                rows.addArrangedSubview(labels)
                rows.addArrangedSubview(values)
                
                labels.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
                values.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
                
                return rows
            }()
            
            view.addArrangedSubview(capacity)
            let barView = BarChartView(size: 5, horizontal: true)
            view.addArrangedSubview(barView)
            self.barView = barView
            
            return view
        }()
        
        view.addArrangedSubview(health)
        
        self.healthField = popupRow(view, title: "\(localizedString("Health")):", value: "").1
        self.cyclesField = popupRow(view, title: "\(localizedString("Cycles")):", value: "").1
        self.temperatureField = popupRow(view, title: "\(localizedString("Temperature")):", value: "").1
        self.powerField = popupRow(view, title: "\(localizedString("Power")):", value: "0 W").1
        self.currentField = popupRow(view, title: "\(localizedString("Current")):", value: "0 mA").1
        self.voltageField = popupRow(view, title: "\(localizedString("Voltage")):", value: "0 V").1
        
        self.batterySection = view
        
        return view
    }
    
    private func initAdapter() -> NSView {
        let view = NSStackView(frame: NSRect(x: 0, y: 0, width: self.frame.width, height: 0))
        view.orientation = .vertical
        view.spacing = 0
        view.addArrangedSubview(SeparatorView(label: localizedString("Power adapter")))
        
        self.chargingStateField = popupRow(view, title: "\(localizedString("Is charging")):", value: "").1
        self.adapterPowerField = popupRow(view, title: "\(localizedString("Power")):", value: "0 W").1
        self.adapterCurrentField = popupRow(view, title: "\(localizedString("Current")):", value: "0 mA").1
        self.adapterVoltageField = popupRow(view, title: "\(localizedString("Voltage")):", value: "0 V").1
        
        self.adapterView = view
        
        return view
    }
    
    private func initProcesses() -> NSView {
        if self.numberOfProcesses == 0 { return NSView() }
        
        let view: NSView = NSView(frame: NSRect(x: 0, y: 0, width: self.frame.width, height: self.processesHeight))
        view.heightAnchor.constraint(equalToConstant: view.bounds.height).isActive = true
        let separator = separatorView(localizedString("Top processes"), origin: NSPoint(x: 0, y: self.processesHeight-Constants.Popup.separatorHeight), width: self.frame.width)
        let container: ProcessesView = ProcessesView(
            frame: NSRect(x: 0, y: 0, width: self.frame.width, height: separator.frame.origin.y),
            values: [(localizedString("Usage"), nil)],
            n: self.numberOfProcesses
        )
        self.processes = container
        
        view.addSubview(separator)
        view.addSubview(container)
        
        self.processesView = view
        return view
    }
    
    // MARK: - Updates
    
    public func usageCallback(_ value: Battery_Usage) {
        let date = Date()
        self.apply(value, to: self.usageCache, render: self.renderUsage)
        DispatchQueue.main.async {
            self.chartHistory.append(value.level, charging: value.isCharging, connected: !value.isBatteryPowered, at: date)
            self.chart?.historyUpdated()
        }
    }
    
    private func renderUsage(_ value: Battery_Usage) {
        self.dashboardBatteryView?.setValue(abs(value.level), connected: !value.isBatteryPowered, charging: value.isCharging)
        if value.isBatteryPowered {
            self.dashboardBatteryStatus?.stringValue = localizedString("On battery")
        } else if value.isCharging {
            self.dashboardBatteryStatus?.stringValue = localizedString("Charging")
        } else if value.optimizedChargingEngaged && !(value.isCharged && value.level >= 1) {
            self.dashboardBatteryStatus?.stringValue = localizedString("On hold")
        } else {
            self.dashboardBatteryStatus?.stringValue = localizedString("Plugged in")
        }
        
        self.levelField?.stringValue = "\(Int(abs(value.level) * 100))%"
        self.levelField?.toolTip = "\(value.currentCapacity) mAh"
        
        self.sourceField?.stringValue = localizedString(value.powerSource)
        
        // Energy Mode is stored per power source, so re-read it on plug and unplug.
        if let last = self.lastBatteryPowered, last != value.isBatteryPowered {
            self.energyModeView?.refresh()
        }
        self.lastBatteryPowered = value.isBatteryPowered
        
        if value.isBatteryPowered {
            self.timeLabelField?.stringValue = "\(localizedString("Time to discharge")):"
            if value.timeToEmpty != -1 && value.timeToEmpty != 0 {
                self.timeField?.stringValue = Double(value.timeToEmpty*60).printSecondsToHoursMinutesSeconds(short: self.timeFormat == "short")
            } else {
                self.timeField?.stringValue = localizedString("Unknown")
            }
            
            if self.adapterView != nil {
                self.adapterView?.removeFromSuperview()
                self.adapterView = nil
                self.resizeToFitContent()
            }
        } else {
            self.timeLabelField?.stringValue = "\(localizedString("Time to charge")):"
            if value.timeToCharge != -1 && value.timeToCharge != 0 {
                self.timeField?.stringValue = Double(value.timeToCharge*60).printSecondsToHoursMinutesSeconds(short: self.timeFormat == "short")
            } else {
                self.timeField?.stringValue = localizedString("Unknown")
            }
            
            if self.adapterView == nil {
                var index: Int = 3
                if let section = self.batterySection, let i = self.arrangedSubviews.firstIndex(of: section) {
                    index = i + 1
                }
                self.insertArrangedSubview(self.initAdapter(), at: index)
                self.resizeToFitContent()
            }
            
            self.chargingStateField?.stringValue = value.isCharging ? localizedString("Yes") : localizedString("No")
            
            var power: String = value.adapterPower > 0 ? "\(value.adapterPower.roundTo(decimalPlaces: 2)) W" : ""
            if value.ACwatts > 0 {
                power = power.isEmpty ? "\(value.ACwatts) W" : "\(power) / \(value.ACwatts) W"
            }
            self.adapterPowerField?.stringValue = power.isEmpty ? "0 W" : power
            
            let adapterCurrent = value.adapterVoltage > 0 ? Int((value.adapterPower / value.adapterVoltage) * 1000) : 0
            self.adapterCurrentField?.stringValue = "\(adapterCurrent) mA"
            self.adapterCurrentField?.toolTip = "\(localizedString("Charging")): \(value.chargingCurrent) mA"
            self.adapterVoltageField?.stringValue = "\(value.adapterVoltage.roundTo(decimalPlaces: 2)) V"
            self.adapterVoltageField?.toolTip = "\(localizedString("Charging")): \((Double(value.chargingVoltage)/1000).roundTo(decimalPlaces: 2)) V"
        }
        
        self.powerField?.stringValue = "\(abs(value.batteryPower).roundTo(decimalPlaces: 2)) W"
        self.currentField?.stringValue = "\(value.current) mA"
        self.voltageField?.stringValue = "\(value.voltage.roundTo(decimalPlaces: 2)) V"
        
        if value.timeToEmpty == -1 || value.timeToCharge == -1 {
            self.timeField?.stringValue = localizedString("Calculating")
        }
        if value.isCharged {
            self.timeField?.stringValue = localizedString("Fully charged")
        } else if value.optimizedChargingEngaged {
            self.timeField?.stringValue = localizedString("On hold")
        }
        
        self.barView?.setValue(ColorValue(Double(value.health)/100, color: .systemGreen))
        self.maxCapacityField?.stringValue = "\(value.maxCapacity) mAh"
        self.designedCapacityField?.stringValue = "\(value.designedCapacity) mAh"
        
        self.healthField?.stringValue = "\(value.health)%"
        self.cyclesField?.stringValue = "\(value.cycles)"
        if let value = value.temperature {
            self.temperatureField?.stringValue = temperature(value)
        } else {
            self.temperatureField?.stringValue = localizedString("Unavailable")
        }
    }
    
    /// New Energy Mode from EnergyModeMonitor; called on the main queue.
    public func energyModeCallback(_ snapshot: EnergyModeSnapshot?) {
        self.dashboardBatteryView?.setEnergyTint(snapshot?.current?.batteryTint)
        self.energyModeView?.update(snapshot)
    }
    
    public func processCallback(_ list: [TopProcess]) {
        self.apply(list, to: self.processesCache, render: self.renderProcesses)
    }
    
    private func renderProcesses(_ list: [TopProcess]) {
        if list.count != self.processes?.count { self.processes?.clear() }
        
        for i in 0..<list.count {
            let process = list[i]
            self.processes?.set(i, process, ["\(process.usage)%"])
        }
    }
    
    public func numberOfProcessesUpdated() {
        if self.processes?.count == self.numberOfProcesses { return }
        
        DispatchQueue.main.async(execute: {
            guard self.contentLoaded else { return }
            self.processesView?.removeFromSuperview()
            self.processesView = nil
            self.processes = nil
            self.addArrangedSubview(self.initProcesses())
            self.processesCache.initialized = false
            self.resizeToFitContent()
        })
    }
    
    // MARK: - Settings
    
    public override func settings() -> NSView? {
        let view = SettingsContainerView()
        
        view.addArrangedSubview(PreferencesSection([
            self.chartDuration.row { [weak self] seconds in
                self?.chartHistory.setDuration(seconds)
                self?.chart?.historyUpdated()
            },
            PreferencesRow(localizedString("Keyboard shortcut"), component: KeyboardShartcutView(
                callback: self.setKeyboardShortcut,
                value: self.keyboardShortcut
            ))
        ]))
        
        return view
    }
}

internal class BatteryView: NSView {
    private var percentage: Double = 0
    private var connected: Bool = false
    private var charging: Bool = false
    /// Low Power / High Power color, as in the menu bar; nil keeps the level colors.
    private var energyTint: NSColor? = nil
    
    public override init(frame: NSRect = NSRect.zero) {
        super.init(frame: frame)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        
        let scale: CGFloat = Swift.min(self.frame.width/130, self.frame.height/60, 1)
        let w: CGFloat = 130 * scale
        let h: CGFloat = 60 * scale
        let x: CGFloat = (self.frame.width - w)/2
        let y: CGFloat = (self.frame.size.height - h) / 2
        let lineWidth: CGFloat = Swift.max(1, 2*scale)
        let pointWidth: CGFloat = 7 * scale
        let batteryFrame = NSBezierPath(roundedRect: NSRect(
            x: x + lineWidth/2,
            y: y + lineWidth/2,
            width: w - pointWidth - lineWidth,
            height: h - lineWidth
        ), xRadius: 16*scale, yRadius: 16*scale)
        
        NSColor.secondaryLabelColor.set()
        
        let bPX: CGFloat = batteryFrame.bounds.origin.x + batteryFrame.bounds.width
        let bPY: CGFloat = batteryFrame.bounds.origin.y + (batteryFrame.bounds.height/2) - (12*scale)
        let batteryPoint = NSBezierPath(roundedRect: NSRect(x: bPX, y: bPY, width: pointWidth, height: 24*scale), xRadius: 6*scale, yRadius: 6*scale)
        batteryPoint.fill()
        
        let batteryPointSeparator = NSBezierPath()
        batteryPointSeparator.move(to: CGPoint(x: bPX, y: batteryFrame.bounds.origin.y))
        batteryPointSeparator.line(to: CGPoint(x: bPX, y: batteryFrame.bounds.origin.y + batteryFrame.bounds.height))
        ctx.saveGState()
        ctx.setBlendMode(.destinationOut)
        NSColor.textColor.set()
        batteryPointSeparator.lineWidth = 6*scale
        batteryPointSeparator.stroke()
        ctx.restoreGState()
        
        batteryFrame.lineWidth = lineWidth
        batteryFrame.stroke()
        
        if self.percentage == 0 {
            return
        }
        
        let innerPadding: CGFloat = 5 * scale
        let innerHeight: CGFloat = h - (innerPadding*2)
        let minWidth: CGFloat = 8 * scale
        let track: CGFloat = w - (16*scale)
        var fillWidth: CGFloat = 0
        if self.percentage > 0 {
            fillWidth = minWidth + (track - minWidth) * CGFloat(self.percentage)
        }
        let fillRadius: CGFloat = Swift.min(12*scale, fillWidth/2, innerHeight/2)
        let inner = NSBezierPath(roundedRect: NSRect(
            x: x + innerPadding,
            y: y + innerPadding,
            width: fillWidth,
            height: innerHeight
        ), xRadius: fillRadius, yRadius: fillRadius)
        let fillColor = self.energyTint ?? self.percentage.batteryColorV2()
        fillColor.set()
        inner.lineWidth = 0
        inner.stroke()
        inner.close()
        inner.fill()
        
        if self.connected {
            let center = CGPoint(
                x: batteryFrame.bounds.origin.x + (batteryFrame.bounds.width/2),
                y: batteryFrame.bounds.origin.y + (batteryFrame.bounds.height/2)
            )
            let symbolName: String = self.charging ? "bolt.fill" : "powerplug.fill"
            let symbolSize: CGFloat = 24 * scale
            
            if self.percentage > 0.55 {
                // White is hard to read on the light Low Power mint.
                let symbolColor: NSColor = self.energyTint == NSColor.systemMint ? .black : .white
                guard let body = self.coloredSymbol(symbolName, color: symbolColor, size: symbolSize) else { return }
                let size: NSSize = body.size
                body.draw(in: NSRect(x: center.x - (size.width/2), y: center.y - (size.height/2), width: size.width, height: size.height))
                return
            }
            
            guard let outline = self.coloredSymbol(symbolName, color: .black, size: symbolSize),
                  let body = self.coloredSymbol(symbolName, color: fillColor, size: symbolSize) else { return }
            
            let size: NSSize = body.size
            let border: CGFloat = Swift.max(1, 2*scale)
            let origin = CGPoint(x: center.x - (size.width/2), y: center.y - (size.height/2))
            
            let steps: Int = 24
            for i in 0..<steps {
                let angle: CGFloat = (CGFloat(i) / CGFloat(steps)) * 2 * .pi
                outline.draw(in: NSRect(
                    x: origin.x + (cos(angle) * border),
                    y: origin.y + (sin(angle) * border),
                    width: size.width,
                    height: size.height
                ), from: .zero, operation: .destinationOut, fraction: 1.0)
            }
            body.draw(in: NSRect(origin: origin, size: size))
        }
    }
    
    public func setValue(_ value: Double, connected: Bool, charging: Bool) {
        if self.percentage == value && self.connected == connected && self.charging == charging { return }
        
        self.percentage = value
        self.connected = connected
        self.charging = charging
        
        DispatchQueue.main.async(execute: {
            self.display()
        })
    }
    
    public func setEnergyTint(_ color: NSColor?) {
        if self.energyTint == color { return }
        self.energyTint = color
        DispatchQueue.main.async(execute: {
            self.display()
        })
    }
    
    private func coloredSymbol(_ name: String, color: NSColor, size: CGFloat) -> NSImage? {
        var config = NSImage.SymbolConfiguration(pointSize: size, weight: .bold)
        config = config.applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        image?.isTemplate = false
        return image
    }
}

// MARK: - Energy mode

/// Shows the Energy Mode of each power source and switches the current one.
/// Stats reads the mode itself (EnergyModeMonitor), so the view works without
/// fancontrold; only changing the mode needs it, since Apple has no public API.
internal class EnergyModeView: NSStackView {
    public var sizeChanged: () -> Void = {}

    private let rowsView = NSStackView()
    private var rows: [EnergyModeSource: EnergyModeRow] = [:]
    private let modeSwitch = EnergyModeSwitch()
    private let setupButton = NSButton()
    private let messageField = NSTextField(wrappingLabelWithString: "")

    private var snapshot: EnergyModeSnapshot? = nil
    /// What fancontrold said last; nil until it answers.
    private var control: EnergyModeAvailability? = nil
    /// Mode being set, shown in the switch until fancontrold answers.
    private var pending: EnergyMode? = nil
    private var note: String? = nil
    private var generation: Int = 0

    public init(width: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 0))

        self.orientation = .vertical
        self.alignment = .centerX
        self.spacing = 0
        self.edgeInsets = .init(top: 0, left: 0, bottom: 4, right: 0)

        self.rowsView.orientation = .vertical
        self.rowsView.spacing = 0
        self.rowsView.edgeInsets = .init(top: 0, left: 0, bottom: 6, right: 0)

        self.modeSwitch.callback = { [weak self] mode in self?.select(mode) }
        self.modeSwitch.setEnabled(false)

        self.setupButton.isBordered = false
        self.setupButton.wantsLayer = true
        self.setupButton.layer?.cornerRadius = Constants.Popup.radius
        self.setupButton.target = self
        self.setupButton.action = #selector(self.openSetupGuide)
        self.setupButton.isHidden = true

        self.messageField.font = .systemFont(ofSize: 10)
        self.messageField.textColor = .secondaryLabelColor
        self.messageField.alignment = .center
        self.messageField.isHidden = true

        self.addArrangedSubview(self.rowsView)
        self.addArrangedSubview(self.modeSwitch)
        self.addArrangedSubview(self.setupButton)
        self.addArrangedSubview(self.messageField)
        self.setCustomSpacing(4, after: self.modeSwitch)

        NSLayoutConstraint.activate([
            self.rowsView.widthAnchor.constraint(equalTo: self.widthAnchor),
            self.modeSwitch.widthAnchor.constraint(equalTo: self.widthAnchor),
            self.modeSwitch.heightAnchor.constraint(equalToConstant: 28),
            self.setupButton.widthAnchor.constraint(equalTo: self.widthAnchor),
            self.setupButton.heightAnchor.constraint(equalToConstant: 26),
            self.messageField.widthAnchor.constraint(equalTo: self.widthAnchor, constant: -Constants.Popup.margins*2)
        ])

        self.update(EnergyModeMonitor.shared.snapshot)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateLayer() {
        self.setupButton.layer?.backgroundColor = (self.isDarkMode ? NSColor(red: 17/255, green: 17/255, blue: 17/255, alpha: 0.25) : NSColor(red: 225/255, green: 225/255, blue: 225/255, alpha: 1)).cgColor
    }

    /// Re-reads the mode and asks fancontrold whether it can change it.
    public func refresh() {
        self.update(EnergyModeMonitor.shared.refreshNow())
        self.generation += 1
        let generation = self.generation
        FanController.shared.energyMode { [weak self] availability in
            guard let self, self.generation == generation else { return }
            self.control = availability
            self.note = nil
            self.render()
        }
    }

    /// New value from EnergyModeMonitor.
    public func update(_ snapshot: EnergyModeSnapshot?) {
        self.snapshot = snapshot
        self.render()
    }

    private func select(_ mode: EnergyMode) {
        guard self.pending == nil, let snapshot = self.snapshot, snapshot.current != mode else { return }
        self.generation += 1
        let generation = self.generation
        self.pending = mode
        self.note = nil
        self.render()
        FanController.shared.setEnergyMode(mode) { [weak self] availability in
            guard let self, self.generation == generation else { return }
            // Read the real state back; this also updates the menu bar at once.
            let latest = EnergyModeMonitor.shared.refreshNow()
            guard case .failed(let message) = availability else {
                self.pending = nil
                self.control = availability
                self.update(latest)
                return
            }
            // Keep the reason on screen and ask whether the daemon is still usable.
            FanController.shared.energyMode { [weak self] control in
                guard let self, self.generation == generation else { return }
                self.pending = nil
                self.control = control
                self.note = "\(localizedString("Could not change energy mode")): \(message)"
                self.update(EnergyModeMonitor.shared.snapshot)
            }
        }
    }

    private func render() {
        let snapshot = self.snapshot
        let source = snapshot?.currentSource
        var sizeChanged = false

        // Status: one row per power source; the one in effect now is highlighted.
        let sources = snapshot?.sources ?? []
        if Set(sources) != Set(self.rows.keys) {
            self.rows.values.forEach { $0.removeFromSuperview() }
            self.rows = [:]
            for item in sources {
                let row = EnergyModeRow(source: item)
                self.rowsView.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: self.rowsView.widthAnchor).isActive = true
                self.rows[item] = row
            }
            sizeChanged = true
        }
        for (item, row) in self.rows {
            row.update(mode: snapshot?.modes[item], current: item == source, single: self.rows.count == 1)
        }
        if self.rowsView.isHidden != sources.isEmpty {
            self.rowsView.isHidden = sources.isEmpty
            sizeChanged = true
        }

        // Switch: always shows the mode in effect; usable only through fancontrold.
        let supported = source.flatMap { snapshot?.supportedModes[$0] } ?? EnergyMode.allCases
        self.modeSwitch.update(selected: self.pending ?? snapshot?.current, supported: supported)
        var note = self.note
        var canChange = false
        var setupTitle: String? = nil
        switch self.control {
        case .available?:
            canChange = source != nil && self.pending == nil
        case .controllerUnavailable?:
            setupTitle = "Set up FanController to change energy mode"
        case .controllerOutdated?:
            setupTitle = "Update FanController to change energy mode"
        case .failed(let reason)?:
            note = note ?? reason
        case nil:
            break
        }
        self.modeSwitch.setEnabled(canChange)
        if let source {
            self.modeSwitch.toolTip = localizedString(source == .battery ? "Applies while on battery" : "Applies while on power adapter")
        } else {
            self.modeSwitch.toolTip = nil
        }

        if let setupTitle {
            self.setupButton.attributedTitle = NSAttributedString(string: localizedString(setupTitle), attributes: [
                .foregroundColor: NSColor.secondaryLabelColor,
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold)
            ])
        }
        if self.setupButton.isHidden != (setupTitle == nil) {
            self.setupButton.isHidden = setupTitle == nil
            sizeChanged = true
        }

        let wasHidden = self.messageField.isHidden
        self.messageField.stringValue = note ?? ""
        self.messageField.isHidden = note == nil
        if wasHidden != self.messageField.isHidden || note != nil {
            sizeChanged = true
        }

        if sizeChanged {
            self.sizeChanged()
        }
    }

    @objc private func openSetupGuide() {
        FanController.shared.openSetupGuide()
    }
}

/// "Battery:  [leaf] Low Power" — a popup row with the mode as a colored badge.
private class EnergyModeRow: NSStackView {
    private let source: EnergyModeSource
    private let titleField: LabelField
    private let badge = EnergyModeBadge()

    init(source: EnergyModeSource) {
        self.source = source
        self.titleField = LabelField(source == .battery ? "\(localizedString("Battery")):" : "\(localizedString("Power adapter")):")
        super.init(frame: NSRect(x: 0, y: 0, width: 0, height: 24))

        self.orientation = .horizontal
        self.alignment = .centerY
        self.distribution = .fill
        self.spacing = 4

        self.titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        self.addArrangedSubview(self.titleField)
        self.addArrangedSubview(NSView())
        self.addArrangedSubview(self.badge)
        self.heightAnchor.constraint(equalToConstant: 24).isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(mode: EnergyMode?, current: Bool, single: Bool) {
        self.badge.mode = mode
        // The source not powering the Mac now is dimmed: its mode applies later.
        self.alphaValue = current || single ? 1 : 0.5
        let name = localizedString(self.source == .battery ? "On battery" : "On power adapter")
        let state: String
        if current {
            state = localizedString("in effect now")
        } else {
            state = localizedString(self.source == .battery ? "applies after unplugging" : "applies after plugging in")
        }
        self.toolTip = "\(name): \(mode?.title ?? localizedString("Unknown")) (\(state))"
    }
}

/// Capsule tinted with the mode's color: symbol plus name.
private class EnergyModeBadge: NSView {
    var mode: EnergyMode? = nil {
        didSet {
            guard self.mode != oldValue else { return }
            self.reload()
        }
    }

    private let imageView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        self.wantsLayer = true
        self.layer?.cornerRadius = 9

        self.imageView.imageScaling = .scaleProportionallyDown
        self.titleField.font = .systemFont(ofSize: 11, weight: .semibold)
        self.titleField.textColor = .labelColor

        let stack = NSStackView(views: [self.imageView, self.titleField])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        stack.edgeInsets = .init(top: 0, left: 7, bottom: 0, right: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: self.trailingAnchor),
            stack.topAnchor.constraint(equalTo: self.topAnchor),
            stack.bottomAnchor.constraint(equalTo: self.bottomAnchor),
            self.heightAnchor.constraint(equalToConstant: 18),
            self.imageView.widthAnchor.constraint(equalToConstant: 13),
            self.imageView.heightAnchor.constraint(equalToConstant: 13)
        ])
        self.setContentHuggingPriority(.required, for: .horizontal)
        self.reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateLayer() {
        super.updateLayer()
        self.paint()
    }

    private func reload() {
        self.titleField.stringValue = self.mode?.title ?? localizedString("Unknown")
        self.imageView.image = self.mode?.symbol(size: 10)
        self.imageView.isHidden = self.mode == nil
        self.paint()
    }

    private func paint() {
        let color = self.mode?.color ?? .secondaryLabelColor
        self.effectiveAppearance.performAsCurrentDrawingAppearance {
            self.layer?.backgroundColor = color.withAlphaComponent(self.isDarkMode ? 0.28 : 0.2).cgColor
        }
    }
}

/// Low Power / Automatic / High Power switch. Each segment carries its mode's
/// colored symbol, and the selected one is tinted with that color.
private class EnergyModeSwitch: NSStackView {
    public var callback: (EnergyMode) -> Void = { _ in }

    private var buttons: [EnergyMode: NSButton] = [:]
    private var selected: EnergyMode? = nil

    init() {
        super.init(frame: .zero)

        self.orientation = .horizontal
        self.alignment = .centerY
        self.distribution = .fillEqually
        self.wantsLayer = true
        self.layer?.cornerRadius = Constants.Popup.radius
        self.spacing = 0
        self.edgeInsets = .init(top: 2, left: 2, bottom: 2, right: 2)

        for mode in EnergyMode.allCases {
            let button = NSButton(title: "", target: self, action: #selector(self.clicked))
            button.setButtonType(.toggle)
            button.isBordered = false
            button.wantsLayer = true
            button.layer?.cornerRadius = Constants.Popup.radius
            button.layer?.backgroundColor = NSColor.clear.cgColor
            let image = mode.symbol(size: 10)
            image?.isTemplate = false
            button.image = image
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
            button.identifier = NSUserInterfaceItemIdentifier(mode.rawValue)
            button.toolTip = mode.title
            self.buttons[mode] = button
            self.addArrangedSubview(button)
            button.heightAnchor.constraint(equalTo: self.heightAnchor, constant: -4).isActive = true
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateLayer() {
        self.layer?.backgroundColor = (self.isDarkMode ? NSColor(red: 17/255, green: 17/255, blue: 17/255, alpha: 0.25) : NSColor(red: 225/255, green: 225/255, blue: 225/255, alpha: 1)).cgColor
        self.paint()
    }

    public func update(selected: EnergyMode?, supported: [EnergyMode]) {
        self.selected = selected
        for (mode, button) in self.buttons {
            button.isHidden = !supported.contains(mode)
        }
        self.paint()
    }

    public func setEnabled(_ enabled: Bool) {
        self.buttons.values.forEach { $0.isEnabled = enabled }
        self.alphaValue = enabled ? 1 : 0.7
    }

    private func paint() {
        let dark = self.isDarkMode
        self.effectiveAppearance.performAsCurrentDrawingAppearance {
            for (mode, button) in self.buttons {
                let on = mode == self.selected
                button.state = on ? .on : .off
                button.layer?.backgroundColor = on ? mode.color.withAlphaComponent(dark ? 0.32 : 0.22).cgColor : NSColor.clear.cgColor
                button.attributedTitle = NSAttributedString(string: mode.title, attributes: [
                    .foregroundColor: on ? NSColor.labelColor : NSColor.secondaryLabelColor,
                    .font: NSFont.systemFont(ofSize: 11, weight: .semibold)
                ])
            }
        }
    }

    @objc private func clicked(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let mode = EnergyMode(rawValue: raw) else { return }
        // A toggle button flips itself; repaint from the model until the daemon confirms.
        self.paint()
        self.callback(mode)
    }
}
