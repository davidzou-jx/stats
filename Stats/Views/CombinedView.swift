//
//  CombinedView.swift
//  Stats
//
//  Created by Serhiy Mytrovtsiy on 09/01/2023
//  Using Swift 5.0
//  Running on macOS 13.1
//
//  Copyright © 2023 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa
import Kit

internal class CombinedView: NSObject, NSGestureRecognizerDelegate {
    private var groups: [Int: CombinedGroup] = [:]
    private var summaryValues: [ModuleType: Double] = [:]
    
    override init() {
        super.init()
        
        self.migrateIfNeeded()
        
        modules.forEach { (m: Module) in
            m.menuBar.callback = { [weak self] in
                if let s = self, !s.groups.isEmpty {
                    if Thread.isMainThread {
                        // Keep the outer width in sync with the module's new layout.
                        s.recalculateAll()
                    } else {
                        DispatchQueue.main.async(execute: {
                            s.recalculateAll()
                        })
                    }
                }
            }
            m.summaryCallback = { [weak self] module, value in
                guard let self else { return }
                self.summaryValues[module] = value
                for group in self.groups.values where group.modules.contains(where: { $0.moduleType == module }) {
                    group.setSummaryValue(for: module, with: value)
                }
            }
        }
        
        NotificationCenter.default.addObserver(self, selector: #selector(listenForModuleRearrrange), name: .moduleRearrange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(listenCombinedModulesPopup), name: .combinedModulesPopup, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(listenForModule), name: .toggleModule, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(listenForPause), name: .pause, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(listenForCombinedGroupsChanged), name: .combinedGroupsChanged, object: nil)
        
        if CombinedGroups.shared.hasGroups() {
            self.reconfigure()
        }
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self, name: .moduleRearrange, object: nil)
        NotificationCenter.default.removeObserver(self, name: .combinedModulesPopup, object: nil)
        NotificationCenter.default.removeObserver(self, name: .toggleModule, object: nil)
        NotificationCenter.default.removeObserver(self, name: .pause, object: nil)
        NotificationCenter.default.removeObserver(self, name: .combinedGroupsChanged, object: nil)
    }
    
    private func migrateIfNeeded() {
        guard !Store.shared.exist(key: "CombinedGroups") else { return }
        guard Store.shared.bool(key: "CombinedModules", defaultValue: false) else { return }
        
        var groups: [String: Int] = [:]
        modules.filter({ $0.enabled }).forEach { (m: Module) in
            groups[m.name] = 1
        }
        CombinedGroups.shared.replace(groups)
        Store.shared.set(key: "CombinedModules", value: false)
    }
    
    private func reconfigure() {
        var desired: [Int: [Module]] = [:]
        modules.filter({ $0.enabled && !Store.shared.bool(key: "pause", defaultValue: false) }).forEach { (m: Module) in
            if let id = CombinedGroups.shared.groupID(for: m.name) {
                desired[id, default: []].append(m)
            }
        }
        
        let desiredIDs = Set(desired.keys)
        self.groups.keys.filter({ !desiredIDs.contains($0) }).forEach { id in
            self.groups[id]?.disable()
            self.groups.removeValue(forKey: id)
        }
        
        desired.sorted(by: { $0.key < $1.key }).forEach { (id, mods) in
            if let group = self.groups[id] {
                group.setModules(mods)
            } else {
                let group = CombinedGroup(id: id)
                self.groups[id] = group
                group.setModules(mods)
                group.enable()
            }
            for module in mods {
                self.groups[id]?.setSummaryValue(for: module.moduleType, with: self.summaryValues[module.moduleType])
            }
        }
    }
    
    private func recalculateAll() {
        self.groups.values.forEach { $0.recalculate() }
    }
    
    private func updateClickHandling() {
        self.groups.values.forEach { $0.updateClickHandling() }
    }
    
    // call when popup appear/disappear
    private func visibilityCallback(_ state: Bool) {}
    
    @objc private func listenForModuleRearrrange() {
        self.recalculateAll()
    }
    
    @objc private func listenCombinedModulesPopup() {
        self.updateClickHandling()
    }
    
    @objc private func listenForPause() {
        DispatchQueue.main.async { self.reconfigure() }
    }

    @objc private func listenForModule() {
        self.reconfigure()
    }
    
    @objc private func listenForCombinedGroupsChanged() {
        DispatchQueue.main.async(execute: {
            self.reconfigure()
        })
    }
}

private class CombinedGroup: NSObject {
    let id: Int
    var modules: [Module] = []
    
    private var menuBarItem: NSStatusItem? = nil
    private var view: NSView = NSView(frame: NSRect(x: 0, y: 0, width: 0, height: Constants.Widget.height))
    private var popup: PopupWindow? = nil
    private let popupView: Popup
    private var clickMonitor: Any?
    private let summary = CombinedSummaryWidget()
    
    private var iconOnly: Bool {
        CombinedModulesWidget.current == .icon
    }
    private var spacing: CGFloat {
        CGFloat(Int(Store.shared.string(key: "CombinedModules_spacing", defaultValue: "")) ?? 0)
    }
    private var separator: Bool {
        Store.shared.bool(key: "CombinedModules_separator", defaultValue: false)
    }
    private var combinedModulesPopup: Bool {
        Store.shared.bool(key: "CombinedModules_popup", defaultValue: true)
    }
    
    private var combinedModulesAlternateDetails: Bool {
        get { Store.shared.bool(key: "CombinedModules_alternateDetails", defaultValue: true) }
        set { Store.shared.set(key: "CombinedModules_alternateDetails", value: newValue) }
    }
    private var combinedModulesModifierKeys: [UInt16] {
        get { Store.shared.array(key: "CombinedModules_modifierKeys", defaultValue: [58]) as? [UInt16] ?? [58] }
        set { Store.shared.set(key: "CombinedModules_modifierKeys", value: newValue) }
    }
    
    init(id: Int) {
        self.id = id
        self.popupView = Popup(modules: [])
        super.init()
        self.clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            guard let self else { return event }
            return self.handleAlternateClick(event)
        }
    }

    deinit {
        if let monitor = self.clickMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }
    
    private func setPortalsVisible(_ visible: Bool) {
        for module in self.modules where module.portal != nil && module.portalVisible != visible {
            module.portalVisible = visible
        }
    }

    func setModules(_ modules: [Module]) {
        let visible = self.popup?.isVisible == true
        if visible { self.setPortalsVisible(false) }
        self.modules.forEach { module in
            module.menuBar.widgets.forEach { $0.item.onClick = nil }
        }
        self.modules = modules.sorted(by: { $0.combinedPosition < $1.combinedPosition })
        self.popupView.setModules(self.modules)
        if visible { self.setPortalsVisible(true) }
        self.recalculate()
        self.updateClickHandling()
    }
    
    func enable() {
        guard self.menuBarItem == nil else { return }
        
        self.menuBarItem = NSStatusBar.system.statusItem(withLength: 0)
        DispatchQueue.main.async(execute: {
            self.menuBarItem?.autosaveName = "CombinedGroup-\(self.id)"
        })
        self.menuBarItem?.button?.addSubview(self.view)
        self.menuBarItem?.button?.image = NSImage()
        self.menuBarItem?.button?.toolTip = "\(localizedString("Combined modules")) \(self.id)"
        
        self.updateClickHandling()
        
        DispatchQueue.main.async(execute: {
            self.recalculate()
        })
    }
    
    func disable() {
        self.setPortalsVisible(false)
        self.popup?.orderOut(nil)
        self.modules.forEach { (m: Module) in
            m.menuBar.widgets.forEach { w in
                w.item.onClick = nil
            }
        }
        if let item = self.menuBarItem {
            NSStatusBar.system.removeStatusItem(item)
        }
        self.menuBarItem = nil
    }
    
    func recalculate() {
        guard let item = self.menuBarItem else { return }
        item.button?.toolTip = "\(localizedString("Combined modules")) \(self.id)"
        item.button?.setAccessibilityLabel(item.button?.toolTip)
        if CombinedModulesWidget.current.isSummaryWidget {
            self.updateSummary()
            return
        }
        
        if self.iconOnly {
            if !(self.view.subviews.first is AppIcon) {
                self.view.subviews.forEach { $0.removeFromSuperview() }
                self.view.addSubview(AppIcon())
            }
            self.view.setFrameSize(NSSize(width: AppIcon.size.width, height: self.view.frame.height))
            if item.length != AppIcon.size.width {
                item.length = AppIcon.size.width
            }
            return
        }
        
        let visibleModules = self.modules.filter({ !$0.menuBar.activeWidgets.isEmpty && $0.menuBar.view.frame.width > 0 })
        let moduleViews = visibleModules.map { $0.menuBar.view }
        self.view.subviews.filter { view in
            !moduleViews.contains(where: { $0 === view })
        }.forEach { $0.removeFromSuperview() }
        var w: CGFloat = 0
        visibleModules.enumerated().forEach { (i, m) in
            if i != 0 {
                w += self.spacing
                if self.separator {
                    let separator = SeparatorLineView(frame: NSRect(x: w, y: 3, width: 1, height: Constants.Widget.height-6))
                    self.view.addSubview(separator)
                    w += separator.frame.width + self.spacing
                }
            }
            if m.menuBar.view.superview !== self.view {
                self.view.addSubview(m.menuBar.view)
            }
            m.menuBar.view.setFrameOrigin(NSPoint(x: w, y: 0))
            w += m.menuBar.view.frame.width
        }
        self.view.setFrameSize(NSSize(width: w, height: self.view.frame.height))
        if item.length != w {
            item.length = w
        }
    }
    
    func setSummaryValue(for module: ModuleType, with value: Double?) {
        self.summary.setValue(for: module, with: value)
        if CombinedModulesWidget.current.isSummaryWidget {
            self.updateSummary()
        }
    }

    private func updateSummary() {
        guard self.menuBarItem != nil else { return }
        let list = self.modules.filter({ $0.config.hasSummary })
        
        if list.isEmpty {
            self.view.subviews.forEach({ $0.removeFromSuperview() })
            self.view.addSubview(AppIcon())
            self.view.setFrameSize(NSSize(width: AppIcon.size.width, height: self.view.frame.height))
            if self.menuBarItem?.length != AppIcon.size.width {
                self.menuBarItem?.length = AppIcon.size.width
            }
            self.menuBarItem?.button?.toolTip = localizedString("Combined modules")
            self.menuBarItem?.button?.setAccessibilityLabel(localizedString("Combined modules"))
            return
        }
        
        if self.summary.superview == nil {
            self.view.subviews.forEach({ $0.removeFromSuperview() })
            self.view.addSubview(self.summary)
        }
        
        self.summary.update(list)
        self.view.setFrameSize(self.summary.frame.size)
        if self.menuBarItem?.length != self.summary.frame.width {
            self.menuBarItem?.length = self.summary.frame.width
        }
        
        self.menuBarItem?.button?.toolTip = self.summary.toolTip
        self.menuBarItem?.button?.setAccessibilityLabel(self.summary.toolTip)
    }
    
    func updateClickHandling() {
        guard let item = self.menuBarItem else { return }
        
        self.modules.forEach { (m: Module) in
            m.menuBar.widgets.forEach { w in
                w.item.onClick = nil
            }
        }

        item.button?.target = self
        item.button?.action = #selector(self.handleClick)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
    }

    @objc private func handleClick() {
        if CombinedModulesWidget.current != .widgets || self.combinedModulesPopup {
            self.togglePopup()
        } else {
            self.openModulePopup()
        }
    }
    
    private func handleAlternateClick(_ event: NSEvent) -> NSEvent? {
        guard let window = self.menuBarItem?.button?.window, event.window == window,
              CombinedModulesWidget.current == .widgets, self.combinedModulesAlternateDetails else { return event }
        
        let flags = CGEventSource.flagsState(.combinedSessionState)
        guard flags.isDisjoint(with: [.maskControl, .maskCommand]) else { return event }
        
        let keys = self.combinedModulesModifierKeys
        let matches = !keys.isEmpty && keys.allSatisfy { key in
            switch key {
            case 60: return flags.contains(.maskShift)
            case 58: return flags.contains(.maskAlternate)
            default: return false
            }
        }
        guard matches else { return event }
        
        if self.combinedModulesPopup {
            self.openModulePopup()
        } else {
            self.togglePopup()
        }
        return nil
    }
    
    private func openModulePopup() {
        guard let window = self.menuBarItem?.button?.window else { return }
        let location = self.view.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        guard self.view.bounds.minX <= location.x && location.x <= self.view.bounds.maxX else { return }
        let modules = self.modules.compactMap { module -> (Module, NSRect)? in
            guard !module.menuBar.activeWidgets.isEmpty else { return nil }
            return (module, module.menuBar.view.frame)
        }
        guard let (module, _) = self.item(at: location.x, in: modules) else { return }

        var userInfo: [String: Any] = [
            "module": module.name,
            "origin": window.frame.origin,
            "center": window.frame.width/2
        ]
        let widgetLocation = module.menuBar.view.convert(location, from: self.view)
        let widgets = module.menuBar.activeWidgets.map { ($0, $0.item.frame) }
        if let (widget, _) = self.item(at: widgetLocation.x, in: widgets) {
            userInfo["widget"] = widget.type
            if let route = widget.popupRoute() {
                userInfo.merge(route) { $1 }
            }
        }
        NotificationCenter.default.post(name: .togglePopup, object: nil, userInfo: userInfo)
    }

    private func item<T>(at x: CGFloat, in items: [(T, NSRect)]) -> (T, NSRect)? {
        if let item = items.first(where: { $0.1.minX <= x && x < $0.1.maxX }) {
            return item
        }
        return items.filter({ $0.1.minX <= x }).max(by: { $0.1.minX < $1.1.minX }) ??
            items.min(by: { $0.1.minX < $1.1.minX })
    }

    private func togglePopup() {
        guard let item = self.menuBarItem, let window = item.button?.window else { return }
        if self.popup == nil {
            self.popup = PopupWindow(title: "Combined group \(self.id)", module: .combined, view: self.popupView) { [weak self] visible in
                self?.setPortalsVisible(visible)
            }
        }
        guard let popup = self.popup else { return }
        let wasVisible = popup.isVisible
        let openedWindows = NSApplication.shared.windows.compactMap({ $0 as? PopupWindow }).filter({ $0 !== popup })
        openedWindows.forEach({ $0.orderOut(nil) })
        
        if !wasVisible {
            popup.contentView?.invalidateIntrinsicContentSize()
            
            let windowCenter = popup.contentView!.intrinsicContentSize.width / 2
            var x = window.frame.origin.x - windowCenter + window.frame.width/2
            let y = window.frame.origin.y - popup.contentView!.intrinsicContentSize.height - 3
            
            let buttonPoint = NSPoint(x: window.frame.midX, y: window.frame.midY)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(buttonPoint) }) ?? NSScreen.main {
                if x + popup.contentView!.intrinsicContentSize.width > screen.frame.maxX {
                    x = screen.frame.maxX - popup.contentView!.intrinsicContentSize.width - 3
                }
                if x < screen.frame.minX {
                    x = screen.frame.minX + 3
                }
            }
            
            popup.show(at: NSPoint(x: x, y: y))
        } else {
            popup.orderOut(nil)
        }
    }
}

private class CombinedSummaryWidget: NSView {
    private var values: [(ModuleType, Double?)] = []
    
    private var color: NSColor { self.isDarkMode ? .white : .black }
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        switch CombinedModulesWidget.current {
        case .rings: self.drawRings()
        case .dial: self.drawDial()
        default: self.drawBars()
        }
    }
    
    private func color(for value: Double?, moduleType: ModuleType) -> NSColor {
        guard let value else { return self.color }
        return (moduleType == .battery ? value < 0.1 : value > 0.9) ? .systemRed : self.color
    }
    
    private func drawBars() {
        let height: CGFloat = min(16, self.bounds.height - 4)
        let width = CGFloat(self.values.count) * 6 - 2
        let origin = ((self.bounds.width - width) / 2).rounded()
        let y = ((self.bounds.height - height) / 2).rounded()
        
        for (i, (module, value)) in self.values.enumerated() {
            let color = self.color(for: value, moduleType: module)
            let rect = NSRect(x: origin + CGFloat(i) * 6, y: y, width: 4, height: height)
            let track = NSBezierPath(roundedRect: rect, xRadius: 1, yRadius: 1)
            color.withAlphaComponent(0.25).setFill()
            track.fill()
            
            if let value, value > 0 {
                let fill = NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: height * CGFloat(value))
                NSGraphicsContext.saveGraphicsState()
                track.addClip()
                color.setFill()
                NSBezierPath(rect: fill).fill()
                NSGraphicsContext.restoreGraphicsState()
            }
        }
    }
    
    private func drawRings() {
        guard !self.values.isEmpty else { return }
        let diameter = min(20, self.bounds.height - 2)
        let spacing = min(3, diameter / (CGFloat(self.values.count) * 2))
        let lineWidth = spacing - 0.5
        let center = NSPoint(x: self.bounds.midX, y: self.bounds.midY)
        
        for (i, (module, value)) in self.values.enumerated() {
            let color = self.color(for: value, moduleType: module)
            let radius = (diameter - lineWidth) / 2 - CGFloat(i) * spacing
            let track = NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            track.lineWidth = lineWidth
            color.withAlphaComponent(0.25).setStroke()
            track.stroke()
            
            if let value, value > 0 {
                color.setStroke()
                if value == 1 {
                    track.stroke()
                } else {
                    let fill = NSBezierPath()
                    fill.lineWidth = lineWidth
                    fill.lineCapStyle = .round
                    fill.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - CGFloat(value) * 360, clockwise: true)
                    fill.stroke()
                }
            }
        }
    }
    
    private func drawDial() {
        guard !self.values.isEmpty else { return }
        let lineWidth: CGFloat = 2.5
        let radius = (min(20, self.bounds.height - 2) - lineWidth) / 2
        let center = NSPoint(x: self.bounds.midX, y: self.bounds.midY)
        let segment = 360 / CGFloat(self.values.count)
        let gap: CGFloat = self.values.count > 1 ? 32 : 0
        
        for (i, (module, value)) in self.values.enumerated() {
            let color = self.color(for: value, moduleType: module)
            let start = 90 - CGFloat(i) * segment - gap / 2
            let length = segment - gap
            let track = NSBezierPath()
            track.lineWidth = lineWidth
            track.lineCapStyle = .round
            track.appendArc(withCenter: center, radius: radius, startAngle: start, endAngle: start - length, clockwise: true)
            color.withAlphaComponent(0.25).setStroke()
            track.stroke()
            
            if let value, value > 0 {
                let fill = NSBezierPath()
                fill.lineWidth = lineWidth
                fill.lineCapStyle = .round
                fill.appendArc(withCenter: center, radius: radius, startAngle: start, endAngle: start - length * CGFloat(value), clockwise: true)
                color.setStroke()
                fill.stroke()
            }
        }
    }
    
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        self.needsDisplay = true
    }
    
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    
    fileprivate func setValue(for module: ModuleType, with value: Double?) {
        let value = value.flatMap({ $0.isFinite ? min(max($0, 0), 1) : nil })
        if let index = self.values.firstIndex(where: { $0.0 == module }) {
            self.values[index].1 = value
        } else {
            self.values.append((module, value))
        }
    }
    
    fileprivate func update(_ list: [Module]) {
        self.values = list.map { module in
            (module.moduleType, self.values.first(where: { $0.0 == module.moduleType })?.1)
        }
        let width: CGFloat = CombinedModulesWidget.current == .bars ? max(22, CGFloat(self.values.count) * 6 + 2) : 22
        self.setFrameSize(NSSize(width: width, height: Constants.Widget.height))
        self.toolTip = list.map { module in
            let value = self.values.first(where: { $0.0 == module.moduleType })?.1.map({ "\(Int($0 * 100))%" }) ?? localizedString("Unknown")
            return "\(localizedString(module.name)): \(value)"
        }.joined(separator: "\n")
        self.needsDisplay = true
    }
}

private class SeparatorLineView: NSView {
    override var wantsUpdateLayer: Bool { true }
    
    override init(frame: NSRect) {
        super.init(frame: frame)
        self.wantsLayer = true
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func updateLayer() {
        self.layer?.backgroundColor = (self.isDarkMode ? NSColor.white : NSColor.black).cgColor
    }
    
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        self.needsDisplay = true
    }
}

private class Popup: NSStackView, Popup_p {
    fileprivate var keyboardShortcut: [UInt16] = []
    fileprivate var sizeCallback: ((NSSize) -> Void)? = nil
    private var modules: [Module] = []
    
    init(modules: [Module]) {
        self.keyboardShortcut = Store.shared.array(key: "CombinedModules_popup_keyboardShortcut", defaultValue: []) as? [UInt16] ?? []
        self.modules = modules
        
        super.init(frame: NSRect(x: 0, y: 0, width: Constants.Popup.width, height: 0))
        
        self.orientation = .vertical
        self.distribution = .fill
        self.alignment = .width
        self.spacing = Constants.Popup.spacing*3
        
        self.reinit()
        
        NotificationCenter.default.addObserver(self, selector: #selector(self.reinit), name: .toggleModule, object: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self, name: .toggleModule, object: nil)
        NotificationCenter.default.removeObserver(self, name: .pause, object: nil)
    }
    
    fileprivate func setModules(_ modules: [Module]) {
        self.modules = modules
        self.reinit()
    }
    
    fileprivate func settings() -> NSView? { return nil }
    fileprivate func appear() {}
    fileprivate func disappear() {}
    fileprivate func setKeyboardShortcut(_ binding: [UInt16]) {
        self.keyboardShortcut = binding
        Store.shared.set(key: "CombinedModules_popup_keyboardShortcut", value: binding)
    }
    
    @objc private func reinit() {
        self.subviews.forEach({ $0.removeFromSuperview() })
        
        let availableModules = self.modules.filter({ $0.enabled && $0.portal != nil })
        var modulesHeight: CGFloat = 0
        availableModules.forEach { (m: Module) in
            if let p = m.portal {
                modulesHeight += p.height
                self.addArrangedSubview(p)
                p.widthAnchor.constraint(equalTo: self.widthAnchor).isActive = true
            }
        }
        
        let h = modulesHeight + (CGFloat(availableModules.count-1)*self.spacing)
        if h > 0 {
            self.setFrameSize(NSSize(width: self.frame.width, height: h))
            self.sizeCallback?(self.frame.size)
        }
    }
}
