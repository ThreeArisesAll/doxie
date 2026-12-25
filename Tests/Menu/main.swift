import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let comp = try Companion(folder, tracePath: nil)
app.delegate = comp
let defaults = UserDefaults.standard
let keys =
    Options.choices.map { $0.key } + SoundOption.allCases.map { $0.rawValue }
    + ["paused", MenuLanguage.preferenceKey]
let prior = keys.map { defaults.object(forKey: $0) }
defaults.removeObject(forKey: MenuLanguage.preferenceKey)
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
func soundItem(_ option: SoundOption) -> NSMenuItem? {
    comp.ui.menu.items.first { ($0.representedObject as? SoundOption) == option }
}
func selectLanguage(_ name: String) {
    let menu = comp.ui.menu
    let list = (menu.item(withTitle: "Language") ?? menu.item(withTitle: "语言"))?.submenu
    guard let list, let item = list.item(withTitle: name) else {
        record(false, "missing language " + name)
        return
    }
    list.performActionForItem(at: list.index(of: item))
    record(list.items.map { $0.title } == ["English", "简体中文"], "language names stay readable")
    record(list.items.filter { $0.state == .on }.map { $0.title } == [name], "selected language " + name)
}
func verifyMenu(_ language: MenuLanguage) {
    let menu = comp.ui.menu
    let english = language == .english
    let groupTitles =
        english
        ? ["Dog Size", "Ball Size", "Follow Speed", "Language"]
        : ["小狗尺寸", "网球直径", "跟随速度", "语言"]
    let choices =
        english
        ? [
            ["Small", "Standard", "Large", "Extra Large"], ["Fine · 10 pt", "Standard · 13 pt", "Large · 17 pt"],
            ["Relaxed", "Natural", "Quick"],
        ]
        : [["小", "标准", "大", "特大"], ["精细 · 10 pt", "标准 · 13 pt", "清晰 · 17 pt"], ["悠闲", "自然", "敏捷"]]
    let groups = menu.items.filter { $0.submenu != nil }
    record(groups.map { $0.title } == groupTitles, "settings groups " + language.name)
    record(groups.compactMap { $0.submenu?.title } == groupTitles, "submenu labels " + language.name)
    record(groups.prefix(3).compactMap { $0.submenu?.items.map { $0.title } } == choices, "options " + language.name)
    record(
        groups.last?.submenu?.items.filter { $0.state == .on }.map { $0.title } == [language.name], "language checkmark"
    )
    record(soundItem(.paw)?.title == (english ? "Paw Tap Sounds" : "拍击音效"), "paw label")
    record(soundItem(.bark)?.title == (english ? "Bark Sounds" : "犬吠音效"), "bark label")
    let login =
        english ? ["Launch at Login", "Allow Launch at Login in System Settings…"] : ["登录时启动", "在系统设置中允许登录时启动…"]
    record(menu.items.contains { login.contains($0.title) }, "login label")
    let playing = english ? "Pause and Restore System Pointer" : "暂停并恢复系统指针"
    let paused = english ? "Enable Doxie" : "启用动态光标"
    record(menu.items.first?.title == (Options.enabled ? playing : paused), "pause label")
    record(
        menu.items.last?.title == (english ? "Quit Doxie" : "退出 Doxie") && menu.items.last?.keyEquivalent == "q",
        "quit command")
    let note = menu.item(withTitle: english ? "Using the system pointer" : "当前保留系统指针")
    record(note?.isHidden == (comp.cursor.supported || !Options.enabled), "compatibility label")
}
func afterRender(_ width: CGFloat, _ verify: @escaping () -> Void) {
    let deadline = ProcessInfo.processInfo.systemUptime + 3
    func inspect() {
        let ready =
            dog()?.contentView?.layer?.sublayers?.first?.frame.width == width
            && panels().count >= 2 && !CursorBridge.isVisible
        if ready || ProcessInfo.processInfo.systemUptime >= deadline {
            record(ready, "visible and rendered at \(Int(width)) pt")
            verify()
        } else {
            later(0.04, inspect)
        }
    }
    later(0.04, inspect)
}

func checkInitialMenu() {
    let p = panels()
    record(p.count >= 2, "character and ball windows")
    record(
        !p.isEmpty
            && p.allSatisfy {
                $0.ignoresMouseEvents && !$0.canBecomeKey && !$0.canBecomeMain && !$0.isOpaque && !$0.hasShadow
            }, "transparent non-key pass-through")
    record(!CursorBridge.isVisible, "native pointer hidden")
    record(MenuLanguage.current == .english, "default English")
    verifyMenu(.english)
    selectLanguage("简体中文")
    record(defaults.string(forKey: MenuLanguage.preferenceKey) == "zh-Hans", "save Chinese")
    verifyMenu(.chinese)
    let m = comp.ui.menu
    for option in SoundOption.allCases {
        guard let item = soundItem(option) else {
            record(false, "missing sound")
            continue
        }
        let index = m.index(of: item)
        record(option.enabled, item.title + " enabled by default")
        m.performActionForItem(at: index)
        record(!option.enabled && item.state == .off, item.title + " off")
        selectLanguage("English")
        record(!option.enabled && item.state == .off, item.title + " remains off")
        record(SoundOption.allCases.filter { $0 != option }.allSatisfy { $0.enabled }, "independent sound setting")
        m.performActionForItem(at: index)
        record(option.enabled && item.state == .on, item.title + " on")
        selectLanguage("简体中文")
    }
    let dismiss = Timer(timeInterval: 0.85, repeats: false) { _ in m.cancelTracking() }
    RunLoop.main.add(dismiss, forMode: .eventTracking)
    comp.ui.openMenu()
    later(0.05, checkPausedMenu)
}
func checkPausedMenu() {
    toggle(false)
    record(panels().isEmpty, "all overlays removed on pause")
    record(CursorBridge.isVisible, "native pointer restored on pause")
    change(0, 2)
    change(1, 0)
    change(2, 2)
    verifyMenu(.chinese)
    selectLanguage("English")
    verifyMenu(.english)
    record(defaults.string(forKey: MenuLanguage.preferenceKey) == "en", "save English")
    record(!Options.enabled && panels().isEmpty && CursorBridge.isVisible, "language leaves paused state intact")
    for (i, group) in comp.ui.menu.items.compactMap({ $0.submenu }).prefix(3).enumerated() {
        record(
            group.items.filter { $0.state == .on }.count == 1 && group.item(at: [2, 0, 2][i])?.state == .on,
            "retained choice \(i)")
    }
    toggle(true)
    afterRender(210, checkResumedMenu)
}
func checkResumedMenu() {
    record(dog()?.contentView?.layer?.sublayers?.first?.frame.width == 210, "size applied to visible panel")
    record(comp.cursor.diameter == 10, "cursor diameter")
    record(comp.chase.pace == 1.48, "follow speed")
    record(!CursorBridge.isVisible, "resume native replacement")
    record(!app.isActive, "no foreground focus")
    change(0, 1)
    change(1, 1)
    change(2, 1)
    afterRender(158, finish)
}
func finish() {
    record(dog()?.contentView?.layer?.sublayers?.first?.frame.width == 158, "back to normal size")
    for (k, v) in zip(keys, prior) {
        if let v { defaults.set(v, forKey: k) } else { defaults.removeObject(forKey: k) }
    }
    comp.ui.menu.performActionForItem(at: comp.ui.menu.numberOfItems - 1)
}
later(0.18) {
    toggle(true)
    afterRender(CGFloat(ceil(Options.dog.value * 7.44 / 2) * 2), checkInitialMenu)
}
withExtendedLifetime(comp) { app.run() }
