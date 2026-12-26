import AppKit
import ServiceManagement

enum MenuLanguage: String, CaseIterable {
    case english = "en"
    case chinese = "zh-Hans"

    static let preferenceKey = "menuLanguage"
    static var current: MenuLanguage {
        get {
            guard let value = UserDefaults.standard.string(forKey: preferenceKey) else { return .english }
            return MenuLanguage(rawValue: value) ?? .english
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: preferenceKey) }
    }

    var name: String { self == .english ? "English" : "简体中文" }

    func text(_ english: String, _ chinese: String) -> String {
        self == .english ? english : chinese
    }
}

struct Choice {
    let key: String
    let label: (english: String, chinese: String)
    let options: [(english: String, chinese: String)]
    let values: [Float]
    var index: Int {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: key) != nil else { return 1 }
        let item = defaults.integer(forKey: key)
        return values.indices.contains(item) ? item : 1
    }
    var value: Float { values[index] }
    func select(_ i: Int) {
        guard options.indices.contains(i) else { return }
        UserDefaults.standard.set(i, forKey: key)
    }
}

enum Options {
    static let dog = Choice(
        key: "coatScale", label: ("Dog Size", "小狗尺寸"),
        options: [("Small", "小"), ("Standard", "标准"), ("Large", "大"), ("Extra Large", "特大")],
        values: [15, 21, 28, 37])
    static let ball = Choice(
        key: "ballDiameter", label: ("Ball Size", "网球直径"),
        options: [
            ("Fine · 10 pt", "精细 · 10 pt"), ("Standard · 13 pt", "标准 · 13 pt"),
            ("Large · 17 pt", "清晰 · 17 pt"),
        ], values: [10, 13, 17])
    static let speed = Choice(
        key: "followRate", label: ("Follow Speed", "跟随速度"),
        options: [("Relaxed", "悠闲"), ("Natural", "自然"), ("Quick", "敏捷")], values: [0.69, 1, 1.48])
    static let choices = [dog, ball, speed]
    static var enabled: Bool {
        get { !UserDefaults.standard.bool(forKey: "paused") }
        set { UserDefaults.standard.set(!newValue, forKey: "paused") }
    }
}

final class Controls: NSObject, NSMenuDelegate {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    private let toggle = NSMenuItem()
    private let login = NSMenuItem()
    private let languageItem = NSMenuItem()
    private let languages = NSMenu()
    private let characterItem = NSMenuItem()
    private let characterMenu = NSMenu()
    private var characterPacks = [CharacterPack]()
    private var selectedCharacterId = "biscuit"
    private let quit = NSMenuItem()
    private var groups = [NSMenuItem]()
    private let note = NSMenuItem()
    var change: (() -> Void)?
    var switchCursor: (() -> Void)?
    var onSelectCharacter: ((String) -> Void)?
    var onMenu: ((Bool) -> Void)?
    private(set) var opened = false

    func setCharacters(_ packs: [CharacterPack], selected: String) {
        characterPacks = packs
        selectedCharacterId = selected
        if packs.count > 1 && characterItem.menu == nil {
            characterMenu.autoenablesItems = false
            characterItem.submenu = characterMenu
            let idx = min(3, menu.items.count)
            menu.insertItem(characterItem, at: idx)
        } else if packs.count <= 1 && characterItem.menu != nil {
            menu.removeItem(characterItem)
        }
        refresh()
    }

    override init() {
        super.init()
        let icon = NSImage(size: NSSize(width: 27, height: 18), flipped: true) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.setFillColor(NSColor.black.cgColor)
            c.setStrokeColor(NSColor.black.cgColor)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            c.setLineWidth(1.72)
            c.move(to: CGPoint(x: 5, y: 10))
            c.addCurve(to: CGPoint(x: 1.0, y: 4), control1: CGPoint(x: 2.1, y: 8.8), control2: CGPoint(x: 1.6, y: 6.5))
            c.strokePath()
            c.addPath(
                CGPath(
                    roundedRect: CGRect(x: 3.35, y: 7.35, width: 17, height: 6.8), cornerWidth: 3.2, cornerHeight: 3.2,
                    transform: nil))
            c.fillPath()
            for x: CGFloat in [4.1, 7.4, 14.4, 17.5] {
                c.addPath(
                    CGPath(
                        roundedRect: CGRect(x: x, y: 11, width: 2.29, height: 5.66), cornerWidth: 1.08,
                        cornerHeight: 1.08, transform: nil))
                c.fillPath()
            }
            c.fillEllipse(in: CGRect(x: 16.4, y: 1.65, width: 7.09, height: 8.40))
            c.addPath(
                CGPath(
                    roundedRect: CGRect(x: 18.6, y: 4.67, width: 7.76, height: 4.07), cornerWidth: 1.9,
                    cornerHeight: 1.9, transform: nil))
            c.fillPath()
            c.setBlendMode(.clear)
            c.fillEllipse(in: CGRect(x: 20.53, y: 3.76, width: 1.32, height: 1.32))
            c.fillEllipse(in: CGRect(x: 13.78, y: 1.54, width: 5.62, height: 8.88))
            c.setBlendMode(.normal)
            c.fillEllipse(in: CGRect(x: 14.6, y: 1.67, width: 3.88, height: 7.34))
            return true
        }
        icon.isTemplate = true
        status.button?.image = icon
        status.button?.focusRingType = .none
        status.button?.setAccessibilityLabel("Doxie")
        menu.autoenablesItems = false
        menu.delegate = self
        toggle.target = self
        toggle.action = #selector(flip)
        menu.addItem(toggle)
        note.isEnabled = false
        menu.addItem(note)
        menu.addItem(.separator())
        for (i, choice) in Options.choices.enumerated() {
            let top = NSMenuItem()
            let list = NSMenu()
            list.autoenablesItems = false
            for j in choice.options.indices {
                let option = NSMenuItem(title: "", action: #selector(choose(_:)), keyEquivalent: "")
                option.target = self
                option.tag = i * 10 + j
                list.addItem(option)
            }
            groups.append(top)
            top.submenu = list
            menu.addItem(top)
        }
        menu.addItem(.separator())
        for option in SoundOption.allCases {
            let item = NSMenuItem(title: "", action: #selector(toggleSound(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = option
            menu.addItem(item)
        }
        menu.addItem(.separator())
        languages.autoenablesItems = false
        for language in MenuLanguage.allCases {
            let item = NSMenuItem(title: language.name, action: #selector(setLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = language
            languages.addItem(item)
        }
        languageItem.submenu = languages
        menu.addItem(languageItem)
        login.target = self
        login.action = #selector(atLogin)
        menu.addItem(login)
        quit.action = #selector(exitApp)
        quit.keyEquivalent = "q"
        quit.target = self
        menu.addItem(quit)
        status.menu = menu
        refresh()
    }

    func openMenu() {
        if opened { return }
        if let button = status.button, let window = button.window, window.isVisible && window.frame.minX >= 0 {
            button.performClick(nil)
        } else {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }
    func compatibility(_ supported: Bool) {
        note.isHidden = supported || !Options.enabled
    }
    private func refresh() {
        let language = MenuLanguage.current
        let text = language.text
        status.button?.toolTip = text("Doxie · Fetch", "Doxie · 追球")
        toggle.title =
            Options.enabled
            ? text("Pause and Restore System Pointer", "暂停并恢复系统指针")
            : text("Enable Doxie", "启用动态光标")
        note.title = text("Using the system pointer", "当前保留系统指针")
        status.button?.alphaValue = Options.enabled ? 1 : 0.52
        if characterPacks.count > 1 {
            characterItem.title = text("Character", "角色")
            characterMenu.title = characterItem.title
            characterMenu.removeAllItems()
            var lastGroup = ""
            for pack in characterPacks {
                if !lastGroup.isEmpty && lastGroup != pack.group {
                    characterMenu.addItem(.separator())
                }
                lastGroup = pack.group
                let title = pack.name.text(chinese: language == .chinese)
                let item = NSMenuItem(title: title, action: #selector(pickCharacter(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = pack.id
                item.state = pack.id == selectedCharacterId ? .on : .off
                characterMenu.addItem(item)
            }
        }
        for (choice, group) in zip(Options.choices, groups) {
            guard let list = group.submenu else { continue }
            group.title = text(choice.label.english, choice.label.chinese)
            list.title = group.title
            for (k, item) in list.items.enumerated() {
                let label = choice.options[k]
                item.title = text(label.english, label.chinese)
                item.state = k == choice.index ? .on : .off
            }
        }
        for item in menu.items {
            if let option = item.representedObject as? SoundOption {
                item.title = option == .paw ? text("Paw Tap Sounds", "拍击音效") : text("Bark Sounds", "犬吠音效")
                item.state = option.enabled ? .on : .off
            }
        }
        languageItem.title = text("Language", "语言")
        languages.title = languageItem.title
        for item in languages.items {
            item.state = (item.representedObject as? MenuLanguage) == language ? .on : .off
        }
        let state = SMAppService.mainApp.status
        login.title =
            state == .requiresApproval
            ? text("Allow Launch at Login in System Settings…", "在系统设置中允许登录时启动…")
            : text("Launch at Login", "登录时启动")
        login.state = state == .enabled ? .on : (state == .requiresApproval ? .mixed : .off)
        quit.title = text("Quit Doxie", "退出 Doxie")
    }
    func menuWillOpen(_ menu: NSMenu) {
        opened = true
        onMenu?(true)
        refresh()
    }
    func menuDidClose(_ menu: NSMenu) {
        opened = false
        onMenu?(false)
    }
    @objc private func flip() {
        Options.enabled.toggle()
        refresh()
        switchCursor?()
    }
    @objc private func choose(_ item: NSMenuItem) {
        Options.choices[item.tag / 10].select(item.tag % 10)
        refresh()
        change?()
    }
    @objc private func toggleSound(_ item: NSMenuItem) {
        guard let option = item.representedObject as? SoundOption else { return }
        option.enabled.toggle()
        refresh()
    }
    @objc private func setLanguage(_ item: NSMenuItem) {
        guard let language = item.representedObject as? MenuLanguage else { return }
        MenuLanguage.current = language
        refresh()
    }
    @objc private func atLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            let alert = NSAlert()
            let text = MenuLanguage.current.text
            alert.messageText = text("Couldn’t Update Login Item", "无法更改登录项")
            alert.informativeText =
                text(
                    "Move Doxie to Applications and open it from there, then try again.",
                    "请先把 Doxie 放到「应用程序」，从那里打开后再试。") + "\n" + error.localizedDescription
            alert.addButton(withTitle: text("OK", "好"))
            alert.runModal()
        }
        refresh()
    }
    @objc private func pickCharacter(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        selectedCharacterId = id
        refresh()
        onSelectCharacter?(id)
    }
    @objc private func exitApp() { NSApp.terminate(nil) }
}
