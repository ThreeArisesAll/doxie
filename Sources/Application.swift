import AppKit
import QuartzCore
import simd

final class Companion: NSObject, NSApplicationDelegate {
    let chase = Chase()
    let cursor = BallCursor()
    let model: Model
    let renderer: Renderer
    let skeleton: Skeleton
    private let sounds: SoundEffects
    let characters: [CharacterPack]
    private(set) var activeCharacter: CharacterPack
    let trace: Trace?
    private(set) var ui: Controls!
    private var screens = [NSScreen]()
    private var overlays = [Int: Overlay]()
    private var link: CADisplayLink?
    private var activeScreen: NSScreen?
    private var idle: Timer?
    private var global: Any?
    private var local: Any?
    private var lifecycle = [NSObjectProtocol]()
    private var terms = [DispatchSourceSignal]()
    private var systemBlocked = Set<String>()
    private var running = false
    private var previous = 0.0
    private var buttons = 0
    private var dragUntil = 0.0
    private var lastClick = V2.zero
    private var opacity: Float = 1
    private var lastDown = [-1.0, -1.0]
    private var latestCursor = V2.zero
    private var handlingFrame = false

    init(_ resource: URL, tracePath: String?) throws {
        model = try Model(resource)
        renderer = try Renderer(model)
        skeleton = Skeleton(model)
        sounds = SoundEffects(resource)
        characters = CharacterPack.discover(near: resource)
        let saved = UserDefaults.standard.string(forKey: "characterId") ?? "biscuit"
        activeCharacter = CharacterPack.resolve(characters, saved: saved)
        trace = Trace(tracePath)
        super.init()
    }
    private func cursorLocation() -> V2 {
        let p = NSEvent.mouseLocation
        return V2(Float(p.x), Float(p.y))
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        ui = Controls()
        ui.setCharacters(characters, selected: activeCharacter.id)
        chase.onCue = { [weak self] cue in
            guard let self, self.running, !self.ui.opened else { return }
            self.sounds.play(cue)
        }
        ui.change = { [weak self] in self?.configure() }
        ui.switchCursor = { [weak self] in self?.sync() }
        ui.onSelectCharacter = { [weak self] id in
            guard let self else { return }
            UserDefaults.standard.set(id, forKey: "characterId")
            self.activeCharacter = CharacterPack.resolve(self.characters, saved: id)
            self.applyCharacter()
            self.configure()
        }
        ui.onMenu = { [weak self] open in
            guard let self else { return }
            if open {
                self.cursor.release()
                self.sounds.stop()
            } else if self.running {
                self.wake()
            }
        }
        cursor.start()
        applyCharacter()
        configure()
        observe()
        refreshScreens()
        sync()
    }

    private func applyCharacter() {
        let pack = activeCharacter.id == "biscuit" ? nil : activeCharacter
        do {
            try renderer.setCharacter(pack)
        } catch {
            NSLog("Doxie: %@", String(describing: error))
            try? renderer.setCharacter(nil)
        }
        sounds.loadCharacter(pack)
        if let pack, let rel = pack.cursor_prop.icon {
            cursor.setPropIcon(NSImage(contentsOf: pack.root.appendingPathComponent(rel)))
        } else {
            cursor.setPropIcon(nil)
        }
        let perf = activeCharacter.perf
        chase.responseScale = perf.response_scale
        chase.sprintScale = perf.sprint_scale
        chase.sitDelay = perf.sit_delay
        chase.crashEasterEgg = activeCharacter.supportsCrash
    }

    private func configure() {
        chase.size = Options.dog.value * activeCharacter.scale
        chase.pace = Options.speed.value
        cursor.size(CGFloat(Options.ball.value))
        skeleton.reset()
        if running { wake() }
    }
    private func observe() {
        let system = NSWorkspace.shared.notificationCenter
        func gate(_ name: Notification.Name, _ key: String, _ enabled: Bool) {
            lifecycle.append(
                system.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.gate(key, blocked: enabled)
                })
        }
        gate(NSWorkspace.screensDidSleepNotification, "display", true)
        gate(NSWorkspace.screensDidWakeNotification, "display", false)
        gate(NSWorkspace.willSleepNotification, "system", true)
        gate(NSWorkspace.didWakeNotification, "system", false)
        gate(NSWorkspace.sessionDidResignActiveNotification, "session", true)
        gate(NSWorkspace.sessionDidBecomeActiveNotification, "session", false)
        lifecycle.append(
            system.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) {
                [weak self] _ in
                self?.refreshScreens()
            })
        lifecycle.append(
            system.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
                [weak self] _ in
                guard let self, self.running else { return }
                self.wake()
            })
        NotificationCenter.default.addObserver(
            self, selector: #selector(displayChanged), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
        let dc = DistributedNotificationCenter.default()
        for (key, selector) in [
            ("com.apple.screenIsLocked", #selector(locked)), ("com.apple.screenIsUnlocked", #selector(unlocked)),
            ("com.apple.screensaver.didstart", #selector(saverBegan)),
            ("com.apple.screensaver.didstop", #selector(saverEnded)),
        ] {
            dc.addObserver(
                self, selector: selector, name: NSNotification.Name(key), object: nil,
                suspensionBehavior: .deliverImmediately)
        }
        for value in [SIGTERM, SIGINT, SIGHUP] {
            signal(value, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: value, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            terms.append(source)
        }
    }
    private func gate(_ key: String, blocked: Bool) {
        if blocked { systemBlocked.insert(key) } else { systemBlocked.remove(key) }
        sync()
    }
    @objc private func locked() { gate("lock", blocked: true) }
    @objc private func unlocked() { gate("lock", blocked: false) }
    @objc private func saverBegan() { gate("saver", blocked: true) }
    @objc private func saverEnded() { gate("saver", blocked: false) }
    @objc private func displayChanged() { refreshScreens() }

    private func refreshScreens() {
        screens = NSScreen.screens
        cursor.refresh(screens)
        chase.stages = screens.map { Stage($0.frame) }
        for overlay in overlays.values { overlay.teardown() }
        overlays.removeAll()
        link?.invalidate()
        link = nil
        activeScreen = nil
        if running {
            sounds.stop()
            chase.reset(cursorLocation())
            skeleton.reset()
            wake()
        }
    }

    private func sync() {
        ui.compatibility(cursor.supported)
        if Options.enabled && systemBlocked.isEmpty {
            if running { return }
            running = true
            previous = CACurrentMediaTime()
            latestCursor = cursorLocation()
            chase.reset(latestCursor)
            skeleton.reset()
            buttons = NSEvent.pressedMouseButtons
            let mask: NSEvent.EventTypeMask = [
                .leftMouseDown, .rightMouseDown, .leftMouseUp, .rightMouseUp, .mouseMoved, .leftMouseDragged,
                .rightMouseDragged, .otherMouseDragged, .scrollWheel,
            ]
            global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] e in self?.event(e) }
            local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] e in
                self?.event(e)
                return e
            }
            wake()
        } else {
            stop()
        }
    }

    private func stop() {
        running = false
        sounds.stop()
        cursor.release()
        link?.invalidate()
        link = nil
        activeScreen = nil
        idle?.invalidate()
        idle = nil
        if let g = global {
            NSEvent.removeMonitor(g)
            global = nil
        }
        if let l = local {
            NSEvent.removeMonitor(l)
            local = nil
        }
        for overlay in overlays.values { overlay.hide() }
        trace?.flush()
    }
    private func press(_ idx: Int, _ now: Double, _ eventTime: Double) {
        guard !ui.opened else { return }
        if now - lastDown[idx] < 0.018 && buttons & (1 << idx) != 0 { return }
        buttons |= 1 << idx
        lastDown[idx] = now
        lastClick = cursorLocation()
        dragUntil = 0
        sounds.preparePaw(left: idx == 0)
        chase.tap(left: idx == 0)
        trace?.click(idx == 0, at: eventTime)
    }
    private func event(_ e: NSEvent) {
        guard running else { return }
        let now = CACurrentMediaTime()
        switch e.type {
        case .leftMouseDown, .rightMouseDown:
            if !ui.opened { cursor.check(now, force: true) }
            press(e.type == .leftMouseDown ? 0 : 1, now, e.timestamp)
            wake()
        case .leftMouseUp:
            buttons &= ~1
            if now < dragUntil { dragUntil = now + 0.37 }
        case .rightMouseUp: buttons &= ~2
        default:
            if e.type == .leftMouseDragged || e.type == .otherMouseDragged {
                dragUntil = now + 0.27
            }
            if idle != nil { wake() }
            if !ui.opened { cursor.check(now) }
        }
    }
    private func linkScreen(_ screen: NSScreen) {
        if activeScreen !== screen || link == nil {
            link?.invalidate()
            activeScreen = screen
            let clock = screen.displayLink(target: self, selector: #selector(update(_:)))
            let cap = Float(min(60, max(24, screen.maximumFramesPerSecond)))
            clock.preferredFrameRateRange = CAFrameRateRange(minimum: cap, maximum: cap, preferred: cap)
            clock.add(to: .main, forMode: .common)
            link = clock
        }
        link?.isPaused = false
    }
    private func wake() {
        guard running else { return }
        let wasIdle = idle != nil
        idle?.invalidate()
        idle = nil
        let pt = cursorLocation()
        guard let screen = screens.first(where: { Stage($0.frame).contains(pt) }) ?? screens.first else {
            cursor.release()
            return
        }
        linkScreen(screen)
        let now = CACurrentMediaTime()
        if wasIdle { previous = max(previous, now - 1 / 60) }
        if !ui.opened { cursor.check(now, force: true) }
        if now - previous > 0.004 || wasIdle || overlays.isEmpty { draw(now) }
    }

    @objc private func update(_ sender: CADisplayLink) { draw(CACurrentMediaTime()) }
    private func settle(_ fps: Double) {
        let duration = 1 / fps
        if let existing = idle, abs(existing.timeInterval - duration) < 0.0001 { return }
        idle?.invalidate()
        link?.isPaused = true
        let timer = Timer(timeInterval: duration, repeats: true) { [weak self] _ in self?.draw(CACurrentMediaTime()) }
        timer.tolerance = duration * 0.09
        RunLoop.main.add(timer, forMode: .common)
        idle = timer
    }

    private func draw(_ now: Double) {
        if !running || handlingFrame { return }
        handlingFrame = true
        defer { handlingFrame = false }
        let pt = cursorLocation()
        let dt = Float(max(now - previous, 0.0005))
        previous = now
        let mask = NSEvent.pressedMouseButtons
        for idx in 0..<2 where (mask & ~buttons) & (1 << idx) != 0 { press(idx, now, now) }
        buttons = mask
        if !ui.opened { cursor.check(now) }
        if let screen = screens.first(where: { Stage($0.frame).contains(pt) }), activeScreen !== screen {
            linkScreen(screen)
        }
        if idle != nil && (pt != latestCursor || chase.pose.tapTime < 0.26) {
            idle?.invalidate()
            idle = nil
            link?.isPaused = false
        }
        latestCursor = pt
        chase.advance(cursor: pt, dt: dt)
        let m = chase.pose
        let bones = skeleton.solve(m)
        let reading = cursor.lastKind == .text || cursor.lastKind == .vertical
        if mask & 1 != 0 && simd_distance(pt, lastClick) > 4 { dragUntil = now + 0.28 }
        let movingItem = now < dragUntil
        let strength: Float
        if cursor.supported && cursor.lastKind == nil {
            strength = 0.36
        } else if movingItem {
            strength = 0.25
        } else if reading {
            strength = mix(0.77, 0.38, smooth(0.03, 0.43, chase.mouseRest))
        } else if ui.opened {
            strength = 0.23
        } else {
            strength = 1
        }
        let desired = m.tapTime < 0.19 && !ui.opened ? 1 : strength
        opacity = mix(opacity, desired, damp(24, dt))
        if abs(opacity - desired) < 0.009 { opacity = desired }
        var rendered = false
        var windowID = 0
        for (i, screen) in screens.enumerated() {
            guard let tile = Tile.layout(screen: screen.frame, center: chase.center, size: chase.size, yaw: m.yaw)
            else {
                overlays[i]?.hide()
                continue
            }
            let layer: Overlay
            if let old = overlays[i] {
                layer = old
            } else {
                layer = Overlay(screen, renderer)
                overlays[i] = layer
            }
            do {
                layer.visibility(opacity)
                let drawn = try layer.show(tile, bones, m, chase.size, stats: trace?.submitted)
                rendered = rendered || drawn
                windowID = layer.panel.windowNumber
            } catch {
                stop()
                Options.enabled = false
                NSLog("Doxie: %@", String(describing: error))
                return
            }
        }
        trace?.frame(pt, chase, cursor, rendered, windowID, now: now)
        if chase.sleeping {
            let time = m.clock.truncatingRemainder(dividingBy: 13.8)
            let blinking =
                (2.24...2.59).contains(time) || (5.72...6.36).contains(time) || (10.68...11.07).contains(time)
            settle(blinking ? 24 : (chase.restTime > 10 ? 6 : 8))
        } else if chase.resting {
            settle(24)
        } else if idle != nil {
            idle?.invalidate()
            idle = nil
            link?.isPaused = false
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        stop()
        cursor.finish()
        for overlay in overlays.values { overlay.teardown() }
        lifecycle.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        NotificationCenter.default.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        for source in terms { source.cancel() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        ui?.openMenu()
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
