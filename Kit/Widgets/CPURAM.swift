//
//  CPURAM.swift
//  Kit
//
//  Two-row CPU and RAM usage in the style of the two-row stack widget.
//
//  Copyright © 2026 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa

public enum CPURAMLabel: String {
    case full
    case short
    case none

    fileprivate var rows: (top: String, bottom: String)? {
        switch self {
        case .full: return ("CPU", "RAM")
        case .short: return ("C", "R")
        case .none: return nil
        }
    }
}

internal let CPURAMLabels: [KeyValue_t] = [
    KeyValue_t(key: CPURAMLabel.full.rawValue, value: "CPU/RAM"),
    KeyValue_t(key: CPURAMLabel.short.rawValue, value: "C/R"),
    KeyValue_t(key: CPURAMLabel.none.rawValue, value: "None")
]

// The widget lives in the CPU module's menu bar space but reads both values
// from the modules' summary readings, so the RAM module's own widgets can be
// turned off without affecting it.
public class CPURAMWidget: WidgetWrapper {
    public static let topModule = "CPU"
    public static let bottomModule = "RAM"

    private var labelState: CPURAMLabel = .full
    private var percentageSignState: Bool = true
    private var popupSelectorState: Bool = false

    private var cpuValue: Double? = nil
    private var ramValue: Double? = nil

    private let textCache = WidgetTextCache(limit: 64)

    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .light)
    private static var attributes: [NSAttributedString.Key: Any] {
        [
            NSAttributedString.Key.font: CPURAMWidget.font,
            NSAttributedString.Key.foregroundColor: NSColor.textColor,
            NSAttributedString.Key.paragraphStyle: NSMutableParagraphStyle()
        ]
    }

    public init(title: String, config: NSDictionary?, preview: Bool = false) {
        super.init(.cpuRam, title: title, frame: CGRect(
            x: 0,
            y: Constants.Widget.margin.y,
            width: Constants.Widget.width,
            height: Constants.Widget.height - (2*Constants.Widget.margin.y)
        ))

        if preview {
            self.cpuValue = 0.12
            self.ramValue = 0.58
        } else {
            self.labelState = CPURAMLabel(rawValue: Store.shared.string(key: "\(self.title)_\(self.type.rawValue)_label", defaultValue: self.labelState.rawValue)) ?? .full
            self.percentageSignState = Store.shared.bool(key: "\(self.title)_\(self.type.rawValue)_percentageSign", defaultValue: self.percentageSignState)
            self.popupSelectorState = Store.shared.bool(key: "\(self.title)_\(self.type.rawValue)_popupSelector", defaultValue: self.popupSelectorState)
            NotificationCenter.default.addObserver(self, selector: #selector(self.listenForSummary), name: .moduleSummary, object: nil)
        }

        self.setFrameSize(NSSize(width: self.layout(self.labelState, self.percentageSignState).width, height: self.frame.height))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Drawing

    // Every value is clamped to two digits, so the width only depends on the settings.
    private func layout(_ label: CPURAMLabel, _ percentageSign: Bool) -> (labelWidth: CGFloat, valueX: CGFloat, valueWidth: CGFloat, width: CGFloat) {
        let metrics = WidgetMetrics.current.cpuRam
        var labelWidth: CGFloat = 0
        if let rows = label.rows {
            labelWidth = max(self.text(rows.top).width, self.text(rows.bottom).width).rounded(.up)
        }
        let valueX = metrics.leading + (labelWidth > 0 ? labelWidth + metrics.labelGap : 0)
        let valueWidth = self.text(percentageSign ? "99%" : "99").width.rounded(.up)
        return (labelWidth, valueX, valueWidth, valueX + valueWidth + metrics.trailing)
    }

    private func text(_ value: String) -> WidgetTextCache.Entry {
        self.textCache.entry(value, key: "cpuRam") { CPURAMWidget.attributes }
    }

    internal static func format(_ value: Double?, percentageSign: Bool) -> String {
        guard let value, value.isFinite else { return "-" }
        let percent = min(99, max(0, Int((value * 100).rounded())))
        return "\(percent)\(percentageSign ? "%" : "")"
    }

    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let (label, percentageSign, cpu, ram) = self.queue.sync {
            (self.labelState, self.percentageSignState, self.cpuValue, self.ramValue)
        }
        let layout = self.layout(label, percentageSign)
        let metrics = WidgetMetrics.current.cpuRam
        let rowHeight: CGFloat = self.frame.height / 2
        let rows: [(label: String?, value: Double?, y: CGFloat)] = [
            (label.rows?.top, cpu, rowHeight + 1),
            (label.rows?.bottom, ram, 1)
        ]

        for row in rows {
            if let title = row.label {
                let text = self.text(title)
                let x = metrics.leading + WidgetMetrics.offset(text.width, in: layout.labelWidth, alignment: metrics.labelAlignment)
                text.string.draw(with: CGRect(x: x, y: row.y, width: text.width.rounded(.up), height: rowHeight))
            }
            let value = self.text(CPURAMWidget.format(row.value, percentageSign: percentageSign))
            let x = layout.valueX + WidgetMetrics.offset(value.width, in: layout.valueWidth, alignment: metrics.valueAlignment)
            value.string.draw(with: CGRect(x: x, y: row.y, width: value.width.rounded(.up), height: rowHeight))
        }

        self.setWidth(layout.width)
    }

    // MARK: - Values

    @objc private func listenForSummary(_ notification: Notification) {
        guard let module = notification.userInfo?["module"] as? String,
              module == CPURAMWidget.topModule || module == CPURAMWidget.bottomModule else { return }
        let value = notification.userInfo?["value"] as? Double
        self.setValue(value, for: module)
    }

    public func setValue(_ value: Double?, for module: String) {
        let updated = self.queue.sync { () -> Bool in
            let old = module == CPURAMWidget.topModule ? self.cpuValue : self.ramValue
            guard CPURAMWidget.format(old, percentageSign: true) != CPURAMWidget.format(value, percentageSign: true) else {
                return false
            }
            if module == CPURAMWidget.topModule {
                self.cpuValue = value
            } else {
                self.ramValue = value
            }
            return true
        }
        guard updated else { return }
        DispatchQueue.main.async(execute: {
            self.needsDisplay = true
        })
    }

    // MARK: - Popup

    // The top row opens CPU details and the bottom row RAM details. A module
    // without readings (for example a disabled RAM module) is skipped.
    public override func popupTarget(at point: NSPoint) -> PopupTarget? {
        let (cpu, ram, selector) = self.queue.sync { (self.cpuValue, self.ramValue, self.popupSelectorState) }
        var available: [String] = []
        if cpu != nil { available.append(CPURAMWidget.topModule) }
        if ram != nil { available.append(CPURAMWidget.bottomModule) }

        let clicked = point.y >= self.bounds.midY ? CPURAMWidget.topModule : CPURAMWidget.bottomModule
        let module = available.contains(clicked) ? clicked : available.first ?? CPURAMWidget.topModule
        return PopupTarget(module: module, switcher: selector && available.count > 1 ? available : nil)
    }

    // MARK: - Settings

    public override func settings() -> NSView {
        let view = SettingsContainerView()

        view.addArrangedSubview(PreferencesSection(subtitle: localizedString("Top row opens CPU details, bottom row RAM details"), [
            PreferencesRow(localizedString("Label"), component: self.selectView(
                action: #selector(self.changeLabel),
                items: CPURAMLabels,
                selected: self.labelState.rawValue
            )),
            PreferencesRow(localizedString("Show percentage sign"), component: self.switchView(
                action: #selector(self.togglePercentageSign),
                state: self.percentageSignState
            )),
            PreferencesRow(
                localizedString("Popup selector"),
                localizedString("Switch between CPU and RAM at the top of the popup"),
                component: self.switchView(
                    action: #selector(self.togglePopupSelector),
                    state: self.popupSelectorState
                )
            )
        ]))

        return view
    }

    @objc private func changeLabel(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let label = CPURAMLabel(rawValue: key) else { return }
        self.queue.sync {
            self.labelState = label
        }
        Store.shared.set(key: "\(self.title)_\(self.type.rawValue)_label", value: key)
        self.display()
    }

    @objc private func togglePercentageSign(_ sender: NSControl) {
        let state = controlState(sender)
        self.queue.sync {
            self.percentageSignState = state
        }
        Store.shared.set(key: "\(self.title)_\(self.type.rawValue)_percentageSign", value: state)
        self.display()
    }

    @objc private func togglePopupSelector(_ sender: NSControl) {
        let state = controlState(sender)
        self.queue.sync {
            self.popupSelectorState = state
        }
        Store.shared.set(key: "\(self.title)_\(self.type.rawValue)_popupSelector", value: state)
    }
}
