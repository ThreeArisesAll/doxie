import AppKit
import ServiceManagement

struct Choice {
    let key: String
    let label: String
    let options: [String]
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
        key: "coatScale", label: "小狗尺寸", options: ["小", "标准", "大", "特大"], values: [15, 21, 28, 37])
    static let ball = Choice(
        key: "ballDiameter", label: "网球直径", options: ["精细 · 10 pt", "标准 · 13 pt", "清晰 · 17 pt"], values: [10, 13, 17])
    static let speed = Choice(key: "followRate", label: "跟随速度", options: ["悠闲", "自然", "敏捷"], values: [0.69, 1, 1.48])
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
    private var lists = [NSMenu]()
    private let note = NSMenuItem()
    var change: (() -> Void)?
    var switchCursor: (() -> Void)?
    var onMenu: ((Bool) -> Void)?
    private(set) var opened = false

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
        status.button?.toolTip = "Doxie · 追球"
        status.button?.focusRingType = .none
        status.button?.setAccessibilityLabel("Doxie")
        menu.autoenablesItems = false
        menu.delegate = self
        toggle.target = self
        toggle.action = #selector(flip)
        menu.addItem(toggle)
        note.title = "当前保留系统指针"
        note.isEnabled = false
        menu.addItem(note)
        menu.addItem(.separator())
        for (i, choice) in Options.choices.enumerated() {
            let top = NSMenuItem(title: choice.label, action: nil, keyEquivalent: "")
            let list = NSMenu(title: choice.label)
            list.autoenablesItems = false
            for (j, text) in choice.options.enumerated() {
                let option = NSMenuItem(title: text, action: #selector(choose(_:)), keyEquivalent: "")
                option.target = self
                option.tag = i * 10 + j
                list.addItem(option)
            }
            lists.append(list)
            top.submenu = list
            menu.addItem(top)
        }
        menu.addItem(.separator())
        for option in SoundOption.allCases {
            let item = NSMenuItem(title: option.title, action: #selector(toggleSound(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = option
            menu.addItem(item)
        }
        menu.addItem(.separator())
        login.target = self
        login.action = #selector(atLogin)
        menu.addItem(login)
        let quit = NSMenuItem(title: "退出 Doxie", action: #selector(exitApp), keyEquivalent: "q")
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
        toggle.title = Options.enabled ? "暂停并恢复系统指针" : "启用动态光标"
        status.button?.alphaValue = Options.enabled ? 1 : 0.52
        for (choice, list) in zip(Options.choices, lists) {
            for (k, item) in list.items.enumerated() { item.state = k == choice.index ? .on : .off }
        }
        for item in menu.items {
            if let option = item.representedObject as? SoundOption {
                item.state = option.enabled ? .on : .off
            }
        }
        let state = SMAppService.mainApp.status
        login.title = state == .requiresApproval ? "在系统设置中允许登录时启动…" : "登录时启动"
        login.state = state == .enabled ? .on : (state == .requiresApproval ? .mixed : .off)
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
            alert.messageText = "无法更改登录项"
            alert.informativeText = "请先把 Doxie 放到「应用程序」，从那里打开后再试。\n" + error.localizedDescription
            alert.runModal()
        }
        refresh()
    }
    @objc private func exitApp() { NSApp.terminate(nil) }
}
