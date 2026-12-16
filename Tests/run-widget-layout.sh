#!/bin/sh
set -eu

# Run after a Debug build. Use an isolated preference domain and fake modules;
# never launch Stats or instantiate a real menu bar item or hardware reader.
layout_build_dir="${1:-/private/tmp/stats-widget-width-build}"
layout_test_dir="$(mktemp -d /private/tmp/stats-widget-layout-tests.XXXXXX)"
trap 'rm -rf "$layout_test_dir"' EXIT
python3 - "$layout_test_dir" <<'PY'
from pathlib import Path
import plistlib
import sys
import uuid

directory = Path(sys.argv[1])
source = Path('Stats/Views/CombinedView.swift').read_text()

def declaration(marker, after=0):
    start = source.index(marker, after)
    opening = source.index('{', start)
    depth = 0
    for index in range(opening, len(source)):
        if source[index] == '{':
            depth += 1
        elif source[index] == '}':
            depth -= 1
            if depth == 0:
                return source[start:index + 1]
    raise RuntimeError(f'Unbalanced layout declaration: {marker}')

method = declaration('    func recalculate() {', source.index('private class CombinedGroup:'))
callback = declaration('            m.menuBar.callback = {')
summary_callback = declaration('            m.summaryCallback = {')
summary = declaration('private class CombinedSummaryWidget:').replace('private class', 'class', 1).replace('[Module]', '[GroupModuleFixture]')
summary_methods = '\n'.join(declaration(marker) for marker in (
    '    func setSummaryValue(', '    private func updateSummary() {', '    private func handleAlternateClick('))
summary_methods = summary_methods.replace('private func', 'func').replace(
    'CGEventSource.flagsState(.combinedSessionState)', 'self.modifierFlags')
separator = declaration('private class SeparatorLineView:').replace('private class', 'class', 1)
fixtures = '''import Cocoa
@testable import Kit
final class GroupButtonFixture {
    var toolTip: String?
    var window: NSWindow?
    var accessibilityLabel: String?
    func setAccessibilityLabel(_ value: String?) { accessibilityLabel = value }
}
final class GroupStatusItemFixture {
    var button: GroupButtonFixture? = GroupButtonFixture()
    var changes = 0
    var length: CGFloat = 0 { didSet { changes += 1 } }
}
final class GroupModuleViewFixture: NSView {
    var detachments = 0
    override func viewWillMove(toSuperview newSuperview: NSView?) {
        if self.superview != nil && newSuperview !== self.superview { detachments += 1 }
        super.viewWillMove(toSuperview: newSuperview)
    }
}
final class GroupMenuBarFixture {
    let view: GroupModuleViewFixture
    var activeWidgets: [Int]
    var callback: (() -> Void)?
    init(width: CGFloat, active: Bool) {
        self.view = GroupModuleViewFixture(frame: NSRect(x: 0, y: 0, width: width, height: 22))
        self.activeWidgets = active ? [1] : []
    }
}
final class GroupModuleFixture {
    let menuBar: GroupMenuBarFixture
    var name: String
    let moduleType: ModuleType
    var config: (hasSummary: Bool, ignored: Bool)
    var summaryCallback: ((ModuleType, Double?) -> Void)?
    init(width: CGFloat, active: Bool = true, type: ModuleType = .CPU, name: String = "CPU", hasSummary: Bool = true) {
        self.name = name
        self.moduleType = type
        self.config = (hasSummary, false)
        self.menuBar = GroupMenuBarFixture(width: width, active: active)
    }
}
final class CombinedGroupLayoutFixture {
    let id = 1
    let summary = CombinedSummaryWidget()
    var modifierFlags: CGEventFlags = []
    var combinedModulesAlternateDetails = true
    var combinedModulesModifierKeys: [UInt16] = [58]
    var combinedModulesPopup = true
    var moduleClicks = 0
    var combinedClicks = 0
    func openModulePopup() { moduleClicks += 1 }
    func togglePopup() { combinedClicks += 1 }
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 0, height: 22))
    var menuBarItem: GroupStatusItemFixture? = GroupStatusItemFixture()
    var modules: [GroupModuleFixture] = []
    var iconOnly = false
    var spacing: CGFloat = 0
    var separator = false
'''
(directory / 'GroupLayout.swift').write_text(fixtures + method + '\n' + summary_methods + '\n}\n' + separator + '\n' + summary + '\n')
with (directory / 'GroupLayout.swift').open('a') as target:
    target.write('''final class GroupResizeCoordinatorFixture {
    var groups: [Int: CombinedGroupLayoutFixture] = [:]
    var summaryValues: [ModuleType: Double] = [:]
    func recalculateAll() { groups.values.forEach { $0.recalculate() } }
    func connect(_ m: GroupModuleFixture) {
''' + callback + '\n' + summary_callback + '\n    }\n}\n')
contents = directory / 'WidgetLayout.app' / 'Contents'
(contents / 'MacOS').mkdir(parents=True)
with (contents / 'Info.plist').open('wb') as target:
    plistlib.dump({'CFBundleIdentifier': 'local.stats.widget-layout-tests.' + uuid.uuid4().hex,
                  'CFBundleExecutable': 'WidgetLayout', 'CFBundlePackageType': 'APPL'}, target)
PY
xcrun swiftc \
    -module-cache-path "$layout_build_dir/ModuleCache.noindex" \
    -parse-as-library -I Kit/lldb \
    -F "$layout_build_dir/Build/Products/Debug" -framework Kit \
    -Xlinker -rpath -Xlinker "$layout_build_dir/Build/Products/Debug" \
    "$layout_test_dir/GroupLayout.swift" Tests/WidgetLayout.swift \
    -o "$layout_test_dir/WidgetLayout.app/Contents/MacOS/WidgetLayout"
"$layout_test_dir/WidgetLayout.app/Contents/MacOS/WidgetLayout"
