import AppKit
import QuartzCore

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let arguments = Array(CommandLine.arguments.dropFirst())
let automatic = arguments.contains("--exercise")
let timing = arguments.contains("--load")
let wide = arguments.contains("--full")
let handoff = arguments.contains("--record")
let tag: Int64 = 0x42_4953_4355_4954
let screen = NSScreen.screens[0]
let frame = screen.frame
func report(_ message: String) {
    FileHandle.standardOutput.write(Data((message + "\n").utf8))
}
func stamp() -> Double { CACurrentMediaTime() }

final class Paper: NSView, NSMenuDelegate {
    var left = 0, right = 0, double = 0, drags = 0, wheels = 0
    var contextCount = 0
    var spot = CGPoint.zero
    var status = ""
    weak var currentMenu: NSMenu?
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() {
        addCursorRect(NSRect(x: 0, y: 0, width: bounds.width - 14, height: bounds.height - 142), cursor: .arrow)
        addCursorRect(NSRect(x: 44, y: bounds.height - 140, width: bounds.width - 88, height: 105), cursor: .iBeam)
        addCursorRect(NSRect(x: bounds.maxX - 13, y: 65, width: 12, height: bounds.height - 222), cursor: .columnResize)
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed: 0.986, green: 0.983, blue: 0.966, alpha: 1).setFill()
        bounds.fill()
        NSColor(srgbRed: 0.876, green: 0.875, blue: 0.844, alpha: 1).setFill()
        CGRect(x: 0, y: 38, width: bounds.width, height: 1).fill()
        let c = NSColor(srgbRed: 0.43, green: 0.43, blue: 0.44, alpha: 1)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        let attr: [NSAttributedString.Key: Any] = [.foregroundColor: c, .font: font]
        let text =
            "左键  \(left)      右键  \(right)      双击  \(double)      拖动  \(drags>0 ? "✓":"—")      滚动  \(wheels>0 ? "✓":"—")"
        NSString(string: text).draw(at: CGPoint(x: 24, y: 12), withAttributes: attr)
        let p = status.isEmpty ? "AppKit   ·   鼠标事件检查" : status
        let w = NSString(string: p).size(withAttributes: attr).width
        NSString(string: p).draw(at: CGPoint(x: bounds.width - w - 24, y: 12), withAttributes: attr)
    }
    func note(_ e: NSEvent) {
        spot = convert(e.locationInWindow, from: nil)
        if e.type == .leftMouseDown {
            left += 1
            if e.clickCount == 2 { double += 1 }
        }
        if e.type == .rightMouseDown { right += 1 }
        if e.type == .leftMouseDragged { drags += 1 }
        if e.type == .scrollWheel { wheels += 1 }
        if [.leftMouseDown, .rightMouseDown].contains(e.type) {
            let point = window!.convertPoint(toScreen: e.locationInWindow)
            let actual = NSEvent.mouseLocation
            let d = hypot(point.x - actual.x, point.y - actual.y)
            let kind = e.type == .rightMouseDown ? "right" : (e.clickCount == 2 ? "double" : "left")
            report("event \(stamp()) \(kind) expected \(point) system \(actual) distance \(d) active \(NSApp.isActive)")
            status = String(format: "点击位置   %.1f, %.1f  pt", spot.x, spot.y)
        }
        needsDisplay = true
    }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }
    override func mouseDragged(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        menu.delegate = self
        for name in ["新建段落", "粘贴并匹配样式", "全选"] {
            let item = NSMenuItem(title: name, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        currentMenu = menu
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
    @objc func choose(_ sender: NSMenuItem) { report("menu action \(sender.title)") }
    func menuWillOpen(_ menu: NSMenu) {
        contextCount += 1
        report("context menu opened \(stamp())")
        if automatic || handoff {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.89) { [weak menu] in menu?.cancelTracking() }
        }
    }
}

final class PadWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        if [.leftMouseDown, .rightMouseDown, .leftMouseDragged, .scrollWheel].contains(event.type) {
            (contentView as? Paper)?.note(event)
        }
        super.sendEvent(event)
    }
}

final class Page: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextViewDelegate {
    let window = PadWindow(
        contentRect: CGRect(x: 0, y: 0, width: 952, height: 552),
        styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    let paper = Paper()
    let scroll = NSScrollView()
    let text = NSTextView()
    var clock: Timer?
    var started = 0.0
    var readyAt = 0.0
    var prior = CGPoint.zero
    var lastEvent = CGPoint.zero
    var done = Set<Int>()
    var highlight = 0
    var total = 0
    var down = false
    var rect: CGRect { window.convertToScreen(paper.bounds) }
    var local: Any?
    var isEnding = false
    var source = CGEventSource(stateID: .combinedSessionState)

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "周末散步.txt"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.hasShadow = false
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentView = paper
        paper.focusRingType = .none
        scroll.frame = CGRect(x: 44, y: paper.bounds.maxY - 140, width: paper.bounds.width - 88, height: 105)
        scroll.autoresizingMask = [.width, .minYMargin]
        scroll.hasVerticalScroller = false
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.focusRingType = .none
        text.frame = CGRect(origin: .zero, size: scroll.contentSize)
        text.drawsBackground = false
        text.focusRingType = .none
        text.isEditable = true
        text.isSelectable = true
        text.isVerticallyResizable = true
        text.textContainer?.containerSize = CGSize(width: text.frame.width, height: 10000)
        text.textContainer?.widthTracksTextView = true
        text.autoresizingMask = .width
        text.delegate = self
        let paragraph = NSMutableParagraphStyle()
        paragraph.paragraphSpacing = 11
        let dark = NSColor(srgbRed: 0.175, green: 0.16, blue: 0.198, alpha: 1)
        let gray = NSColor(srgbRed: 0.35, green: 0.34, blue: 0.38, alpha: 1)
        let main = NSMutableAttributedString(
            string: "周末去散步\n",
            attributes: [
                .font: NSFont.systemFont(ofSize: 27, weight: .bold), .foregroundColor: dark, .paragraphStyle: paragraph,
            ])
        main.append(
            NSAttributedString(
                string: "带上网球、小饼干和水。沿着湖边跑一圈，再回草地上歇一会儿。",
                attributes: [.font: NSFont.systemFont(ofSize: 17), .foregroundColor: gray]))
        text.textStorage?.setAttributedString(main)
        scroll.documentView = text
        paper.addSubview(scroll)
        window.center()
        if frame.width > 1300 {
            window.setFrameOrigin(
                CGPoint(
                    x: ((frame.width - window.frame.width) * 0.23).rounded(),
                    y: ((frame.height - window.frame.height) * 0.52).rounded()))
        }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(paper)
        window.acceptsMouseMovedEvents = true
        app.activate(ignoringOtherApps: true)
        prior = NSEvent.mouseLocation
        if wide { window.toggleFullScreen(nil) }
        readyAt = stamp() + (wide ? 1.4 : 0.9)
        local = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) {
            [weak self] e in
            if e.type == .keyDown && e.keyCode == 53 {
                self?.finish("cancelled")
                return nil
            }
            if self?.started ?? 0 > 0 && e.type != .keyDown
                && e.cgEvent?.getIntegerValueField(.eventSourceUserData) != tag
            {
                if self?.clock?.isValid == true { self?.finish("manual mouse input") }
            }
            return e
        }
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in self?.tick() }
        for mode: RunLoop.Mode in [.common, .eventTracking] { RunLoop.main.add(timer, forMode: mode) }
        clock = timer
    }
    func textViewDidChangeSelection(_ notification: Notification) {
        let n = text.selectedRange().length
        highlight = max(highlight, n)
        if n > 0 {
            paper.status = "已选中 \(n) 个字符"
            paper.needsDisplay = true
        }
    }
    func windowDidEnterFullScreen(_ notification: Notification) { report("fullscreen \(rect)") }
    func windowWillClose(_ notification: Notification) { finish("closed") }
    func windowDidResignKey(_ notification: Notification) {
        if started > 0 && (automatic || handoff || timing) && !app.isActive { finish("focus lost") }
    }
    func finish(_ why: String) {
        if isEnding { return }
        isEnding = true
        clock?.invalidate()
        if down && app.isActive { post(.leftMouseUp, lastEvent) }
        paper.currentMenu?.cancelTracking()
        report(
            "finish \(why) left \(paper.left) right \(paper.right) doubles \(paper.double) drag \(paper.drags) wheel \(paper.wheels) selected \(highlight) context \(paper.contextCount) moves \(total)"
        )
        if started > 0 && app.isActive && why == "completed" {
            CGWarpMouseCursorPosition(CGPoint(x: prior.x, y: frame.height - prior.y))
        }
        if window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { NSApp.terminate(nil) }
        } else {
            NSApp.terminate(nil)
        }
    }
    func point(_ x: Double, _ y: Double) -> CGPoint {
        let area = rect
        return CGPoint(x: area.minX + area.width * x / 952, y: frame.height - area.maxY + y)
    }
    func post(_ type: CGEventType, _ at: CGPoint, clicks: Int64 = 1) {
        let onScreen = CGPoint(x: at.x, y: frame.height - at.y)
        guard app.isActive, window.isVisible, window.occlusionState.contains(.visible),
            rect.insetBy(dx: 5, dy: 5).contains(onScreen)
        else { return }
        let right = type == .rightMouseDown || type == .rightMouseUp
        guard
            let e = CGEvent(
                mouseEventSource: source, mouseType: type, mouseCursorPosition: at, mouseButton: right ? .right : .left)
        else { return }
        e.setIntegerValueField(.eventSourceUserData, value: tag)
        if type != .mouseMoved { e.setIntegerValueField(.mouseEventClickState, value: clicks) }
        if type == .mouseMoved || type == .leftMouseDragged { total += 1 }
        e.post(tap: .cghidEventTap)
        lastEvent = at
    }
    func click(_ p: CGPoint, right: Bool = false, count: Int64 = 1) {
        guard app.isActive, window.isKeyWindow, window.occlusionState.contains(.visible) else { return }
        let q = CGPoint(x: p.x, y: frame.height - p.y)
        guard NSWindow.windowNumber(at: q, belowWindowWithWindowNumber: 0) == window.windowNumber else {
            report("skip overlay at \(q)")
            return
        }
        post(right ? .rightMouseDown : .leftMouseDown, p, clicks: count)
        post(right ? .rightMouseUp : .leftMouseUp, p, clicks: count)
    }
    func tick() {
        let now = stamp()
        if isEnding || now < readyAt { return }
        if started == 0 {
            let r = window.frame
            report(
                "ready \(now) \(window.windowNumber) rect \(Int(r.minX)),\(Int(frame.height-r.maxY)),\(Int(r.width)),\(Int(r.height)) active \(app.isActive) screen \(screen.backingScaleFactor)"
            )
            started = now
            if !automatic && !timing && !handoff {
                clock?.invalidate()
                return
            }
            if !CGPreflightPostEventAccess() || !app.isActive {
                finish("unavailable")
                return
            }
        }
        let t = now - started
        guard app.isActive else {
            finish("focus lost")
            return
        }
        func once(_ idx: Int, _ when: Double, _ f: () -> Void) {
            if t >= when && !done.contains(idx) {
                done.insert(idx)
                f()
            }
        }
        func line(_ a: CGPoint, _ b: CGPoint, _ f: Double) -> CGPoint {
            let u = min(1, max(0, f))
            return CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u)
        }
        func smooth(_ a: Double, _ b: Double) -> Double {
            let u = min(1, max(0, (t - a) / (b - a)))
            return u * u * (3 - 2 * u)
        }
        if timing {
            if t < 27.2 {
                let u = t * 1.83
                let x = 476 + 307 * cos(u)
                let y = 317 + 123 * sin(u * 1.95)
                post(.mouseMoved, point(x, y))
            }
            if t > 44.3 { finish("completed") }
            return
        }
        let a = point(212, 292)
        let b = point(365, 292)
        let c = point(751, 295)
        let d = point(594, 357)
        let drag = point(281, 309)
        let start = point(54, 58)
        let end = point(227, 58)
        var p = a
        if t < 0.10 {
            post(.mouseMoved, p)
            return
        }
        if t < 1.58 { return }
        if t < 4.90 {
            p = line(a, b, (t - 1.58) / 3.32)
        } else if t < 6.76 {
            let v = (t - 4.90) / 1.86
            p = line(b, c, v * v * 0.72 + v * 0.28)
        } else if t < 7.44 {
            p = line(c, point(190, 313), smooth(6.76, 7.44))
        } else if t < 8.50 {
            p = line(point(190, 313), point(617, 319), smooth(7.44, 8.5))
        } else if t < 12.16 {
            let u = (t - 8.5) * Double.pi * 2 / 3.66
            p = point(476 + 141 * cos(u), 319 + 141 * sin(u))
        } else if t < 12.74 {
            p = line(point(617, 319), d, smooth(12.16, 12.74))
        } else if t < 15.18 {
            once(1, 14.32) { click(d) }
            once(2, 14.79) { click(d) }
            return
        } else if t < 16.20 {
            p = line(d, drag, smooth(15.18, 16.2))
        } else if t < 17.91 {
            once(3, 16.63) { click(drag, right: true) }
            return
        } else if t < 18.68 {
            p = line(drag, start, smooth(17.91, 18.68))
        } else if t < 19.0 {
            return
        } else if t < 20.19 {
            once(4, 19.0) {
                post(.leftMouseDown, start)
                down = true
            }
            post(.leftMouseDragged, line(start, end, smooth(19, 20.18)))
            return
        } else if t < 20.97 {
            once(5, 20.19) {
                post(.leftMouseUp, end)
                down = false
            }
            return
        } else if t < 21.92 {
            p = line(end, point(661, 311), smooth(20.97, 21.92))
        } else if t < 22.88 {
            once(6, 22.14) { click(point(661, 311)) }
            once(7, 22.27) { click(point(661, 311), count: 2) }
            once(8, 22.53) {
                if let e = CGEvent(
                    scrollWheelEvent2Source: source, units: .line, wheelCount: 1, wheel1: -2, wheel2: 0, wheel3: 0)
                {
                    e.location = point(661, 311)
                    e.setIntegerValueField(.eventSourceUserData, value: tag)
                    e.post(tap: .cghidEventTap)
                }
            }
            return
        } else if t < 24.65 {
            p = line(point(661, 311), point(423, 350), smooth(22.88, 24.65))
            once(9, 23.62) { click(p) }
        } else if t < 27.25 {
            return
        } else {
            finish("completed")
            return
        }
        post(.mouseMoved, p)
    }
}
let page = Page()
app.delegate = page
app.run()
