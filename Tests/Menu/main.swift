import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let comp = try Companion(folder, tracePath: nil)
app.delegate = comp
let defaults = UserDefaults.standard
let keys = Options.choices.map { $0.key } + SoundOption.allCases.map { $0.rawValue } + ["paused"]
let prior = keys.map { defaults.object(forKey: $0) }
for option in SoundOption.allCases { defaults.removeObject(forKey: option.rawValue) }
var failed = false
func record(_ test: Bool, _ s: String) {
    print((test ? "PASS " : "FAIL ") + s)
    if !test { failed = true }
}
func later(_ time: Double, _ work: @escaping () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + time, execute: work)
}
func panels() -> [Glass] { app.windows.compactMap { $0 as? Glass }.filter { $0.isVisible } }
func dog() -> Glass? { panels().first { $0.title == "Doxie" } }
func change(_ i: Int, _ value: Int) {
    let list = comp.ui.menu.items.compactMap { $0.submenu }[i]
    list.performActionForItem(at: value)
    record(
        Options.choices[i].index == value && list.item(at: value)?.state == .on,
        Options.choices[i].key + " " + String(value))
}
func toggle(_ on: Bool) {
    if Options.enabled != on { comp.ui.menu.performActionForItem(at: 0) }
    record(Options.enabled == on, "enabled " + String(on))
}
later(0.18) { toggle(true) }
later(0.67) {
    let p = panels()
    record(p.count >= 2, "character and ball windows")
    record(
        !p.isEmpty
            && p.allSatisfy {
                $0.ignoresMouseEvents && !$0.canBecomeKey && !$0.canBecomeMain && !$0.isOpaque && !$0.hasShadow
            }, "transparent non-key pass-through")
    record(!CursorBridge.isVisible, "native pointer hidden")
    record(comp.ui.menu.items.filter { $0.submenu != nil }.count == 3, "three settings groups")
    record(comp.ui.menu.items.last?.title == "退出 Doxie", "quit command")
    let m = comp.ui.menu
    for option in SoundOption.allCases {
        let index = m.indexOfItem(withTitle: option.title)
        record(index >= 0 && option.enabled, option.title + " enabled by default")
        guard index >= 0 else { continue }
        m.performActionForItem(at: index)
        record(!option.enabled && m.item(at: index)?.state == .off, option.title + " off")
        record(SoundOption.allCases.filter { $0 != option }.allSatisfy { $0.enabled }, "independent sound setting")
        m.performActionForItem(at: index)
        record(option.enabled && m.item(at: index)?.state == .on, option.title + " on")
    }
    let dismiss = Timer(timeInterval: 0.85, repeats: false) { _ in m.cancelTracking() }
    RunLoop.main.add(dismiss, forMode: .eventTracking)
    comp.ui.openMenu()
}
later(1.74) {
    toggle(false)
    record(panels().isEmpty, "all overlays removed on pause")
    record(CursorBridge.isVisible, "native pointer restored on pause")
    change(0, 2)
    change(1, 0)
    change(2, 2)
    toggle(true)
}
later(2.36) {
    record(dog()?.contentView?.layer?.sublayers?.first?.frame.width == 210, "size applied to visible panel")
    record(comp.cursor.diameter == 10, "cursor diameter")
    record(comp.chase.pace == 1.48, "follow speed")
    record(!CursorBridge.isVisible, "resume native replacement")
    record(!app.isActive, "no foreground focus")
    change(0, 1)
    change(1, 1)
    change(2, 1)
}
later(2.87) {
    record(dog()?.contentView?.layer?.sublayers?.first?.frame.width == 158, "back to normal size")
    for (k, v) in zip(keys, prior) {
        if let v { defaults.set(v, forKey: k) } else { defaults.removeObject(forKey: k) }
    }
    comp.ui.menu.performActionForItem(at: comp.ui.menu.numberOfItems - 1)
}
withExtendedLifetime(comp) { app.run() }
