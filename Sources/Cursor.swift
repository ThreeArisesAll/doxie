import AppKit

enum CursorBridge {
    typealias Visibility = @convention(c) () -> UInt32
    static let visible: Visibility? = {
        #if PUBLIC_SYSTEM_ONLY
            return nil
        #else
            guard let handle = dlopen(nil, RTLD_NOW) else { return nil }
            defer { dlclose(handle) }
            guard let procedure = dlsym(handle, "CGCursorIsVisible") else { return nil }
            return unsafeBitCast(procedure, to: Visibility.self)
        #endif
    }()
    static var isVisible: Bool { (visible?() ?? 1) != 0 }

    static func enable() -> Bool {
        #if PUBLIC_SYSTEM_ONLY
            return false
        #else
            typealias GetConnection = @convention(c) () -> Int32
            typealias SetValue = @convention(c) (Int32, Int32, CFString, CFBoolean) -> Int32
            guard let handle = dlopen(nil, RTLD_NOW) else { return false }
            defer { dlclose(handle) }
            guard let current = dlsym(handle, "CGSMainConnectionID") ?? dlsym(handle, "_CGSDefaultConnection"),
                let property = dlsym(handle, "CGSSetConnectionProperty")
            else { return false }
            let connection = unsafeBitCast(current, to: GetConnection.self)()
            guard connection > 0 else { return false }
            return unsafeBitCast(property, to: SetValue.self)(
                connection, connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue) == 0
        #endif
    }
}

extension NSColor {
    convenience init(hex: Int) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

struct PointerShape: Equatable {
    let size: CGSize
    let hot: CGPoint
    let scalable: Bool
    init(_ cursor: NSCursor) {
        let image = cursor.image
        size = image.size
        hot = cursor.hotSpot
        let w = Int(image.size.width * 4)
        scalable = image.representations.contains { $0.pixelsWide > w }
    }
}

enum Pointer: Int, CaseIterable {
    case standard, link, text, vertical
    var native: NSCursor {
        switch self {
        case .standard: return .arrow
        case .link: return .pointingHand
        case .text: return .iBeam
        case .vertical: return .iBeamCursorForVerticalLayout
        }
    }
    var size: NSSize { NSSize(width: 32, height: 32) }
    static let known = allCases.map { PointerShape($0.native) }
    static func classify(_ shape: PointerShape?) -> Pointer? {
        guard let shape else { return nil }
        guard let id = known.firstIndex(where: { $0.size == shape.size && $0.hot == shape.hot }) else { return nil }
        if id == 0 && known[id].scalable && !shape.scalable && NSEvent.pressedMouseButtons != 0 { return nil }
        return Pointer(rawValue: id)
    }

    static func paintBall(radius r: CGFloat, in c: CGContext) {
        c.saveGState()
        c.scaleBy(x: r, y: r)
        func circle(_ radius: CGFloat, _ value: Int) {
            c.setFillColor(NSColor(hex: value).cgColor)
            c.fillEllipse(in: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
        }
        circle(1, 0xffffff)
        circle(0.88, 0x24222a)
        circle(0.763, 0x94bd06)
        c.addEllipse(in: CGRect(x: -0.758, y: -0.758, width: 1.516, height: 1.516))
        c.clip()
        let colors = [0xf4ff59, 0xcaf210, 0x8ac711].map { NSColor(hex: $0).cgColor }
        if let g = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 0.61, 1])
        {
            c.drawLinearGradient(
                g, start: CGPoint(x: -0.38, y: 0.69), end: CGPoint(x: 0.56, y: -0.64),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        c.rotate(by: -0.47)
        c.setLineCap(.round)
        for s: CGFloat in [-1, 1] {
            c.move(to: CGPoint(x: s * 0.71, y: -0.72))
            c.addCurve(
                to: CGPoint(x: s * 0.71, y: 0.72), control1: CGPoint(x: s * 0.101, y: -0.34),
                control2: CGPoint(x: s * 0.101, y: 0.34))
            c.setStrokeColor(NSColor.white.cgColor)
            c.setLineWidth(0.167)
            c.strokePath()
        }
        c.restoreGState()
    }

    func artwork(_ diameter: CGFloat, icon: NSImage? = nil) -> NSImage {
        let image = NSImage(size: size, flipped: false) { r in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.saveGState()
            c.setShouldAntialias(true)
            c.translateBy(x: r.midX, y: r.midY)
            func paintProp(_ radius: CGFloat) {
                if let icon, let cg = icon.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    let s = radius * 2.15
                    c.draw(cg, in: CGRect(x: -s / 2, y: -s / 2, width: s, height: s))
                } else {
                    Pointer.paintBall(radius: radius, in: c)
                }
            }
            if self == .text || self == .vertical {
                if self == .vertical { c.rotate(by: .pi / 2) }
                for (weight, col) in [(CGFloat(2.8), 0xffffff), (1.24, 0x171521)] {
                    c.setLineWidth(weight)
                    c.setLineCap(.round)
                    c.setStrokeColor(NSColor(hex: col).cgColor)
                    c.move(to: CGPoint(x: 0, y: -8.8))
                    c.addLine(to: CGPoint(x: 0, y: 8.8))
                    for sign: CGFloat in [-1, 1] {
                        c.move(to: CGPoint(x: -2.48, y: 9 * sign))
                        c.addQuadCurve(to: CGPoint(x: 2.48, y: 9 * sign), control: CGPoint(x: 0, y: 8.6 * sign))
                    }
                    c.strokePath()
                }
                paintProp(min(4.4, diameter * 0.32))
            } else {
                if self == .link {
                    c.saveGState()
                    let d = diameter * 0.36
                    c.translateBy(x: d, y: d)
                    let path = CGMutablePath()
                    path.move(to: CGPoint(x: -2.8, y: 2.3))
                    path.addLine(to: CGPoint(x: 2.5, y: 2.3))
                    path.addLine(to: CGPoint(x: 2.5, y: -3))
                    path.move(to: CGPoint(x: 2.5, y: 2.3))
                    path.addLine(to: CGPoint(x: -1.6, y: -1.8))
                    c.setLineCap(.round)
                    c.setLineJoin(.round)
                    for (weight, col) in [(CGFloat(3.6), 0xffffff), (1.68, 0x171521)] {
                        c.addPath(path)
                        c.setStrokeColor(NSColor(hex: col).cgColor)
                        c.setLineWidth(weight)
                        c.strokePath()
                    }
                    c.restoreGState()
                }
                paintProp(diameter / 2)
            }
            c.restoreGState()
            return true
        }
        return image
    }
}

final class BallTile {
    let panel: Glass
    private let marker = CALayer()
    private let stage = CALayer()
    private var last: NSImage?
    private var scale: CGFloat = 0
    init(_ screen: NSScreen) {
        let box = NSRect(
            origin: screen.frame.origin,
            size: NSSize(width: min(384, screen.frame.width), height: min(320, screen.frame.height)))
        panel = Glass(box)
        panel.title = "Doxie · Ball"
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        panel.host(stage, scale: screen.backingScaleFactor)
        marker.bounds = CGRect(x: 0, y: 0, width: 32, height: 32)
        marker.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        stage.addSublayer(marker)
    }
    func place(_ p: CGPoint, screen: NSScreen, image: NSImage) {
        let bounds = screen.frame
        let box = panel.ensure(point: p, margin: 18, screen: bounds)
        let pos = CGPoint(x: p.x - box.minX, y: p.y - box.minY)
        let update = last !== image || screen.backingScaleFactor != scale
        if update || marker.position != pos {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if update {
                scale = screen.backingScaleFactor
                stage.contentsScale = scale
                marker.contentsScale = scale
                marker.contents = image.layerContents(forContentsScale: scale)
                last = image
            }
            marker.position = pos
            CATransaction.commit()
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
    func hide() { if panel.isVisible { panel.orderOut(nil) } }
    func teardown() {
        panel.orderOut(nil)
        panel.close()
    }
}

final class BallCursor {
    private var cache = [Pointer: NSImage]()
    private var tiles = [Int: BallTile]()
    private var screens = [NSScreen]()
    private let inspector = DispatchQueue(label: "studio.biscuit.Doxie.cursor", qos: .userInitiated)
    private var sampling = false
    private var current: PointerShape?
    private var lastCheck: Double = -1
    private var previous = CGPoint(x: -99999, y: -99999)
    private var holdsHide = false
    private var retryAt: Double = 0
    private var refusalCount = 0
    private var hiddenAt: Double = 0
    private var hiddenOn = CGMainDisplayID()
    private(set) var supported = false
    private(set) var lastKind: Pointer?
    private(set) var switches = 0
    private(set) var diameter: CGFloat = 13
    private var propIcon: NSImage?
    func start() {
        current = NSCursor.currentSystem.map(PointerShape.init)
        supported = CursorBridge.visible != nil && CursorBridge.enable()
        size(diameter)
    }
    func setPropIcon(_ icon: NSImage?) {
        propIcon = icon
        size(diameter)
    }
    func refresh(_ list: [NSScreen]) {
        release()
        for tile in tiles.values { tile.teardown() }
        tiles.removeAll()
        screens = list
    }
    func size(_ value: CGFloat) {
        diameter = value
        cache = Dictionary(uniqueKeysWithValues: Pointer.allCases.map { ($0, $0.artwork(value, icon: propIcon)) })
        previous = CGPoint(x: -99999, y: -99999)
    }
    func sample(_ now: Double, force: Bool) {
        guard !sampling && (force || now - lastCheck > 0.032) else { return }
        lastCheck = now
        sampling = true
        inspector.async { [weak self] in
            let shape = autoreleasepool { NSCursor.currentSystem.map(PointerShape.init) }
            DispatchQueue.main.async {
                self?.current = shape
                self?.sampling = false
            }
        }
    }
    func check(_ now: Double, force: Bool = false) {
        guard supported && (force || now >= retryAt) else { return }
        sample(now, force: force)
        let old = lastKind
        guard let kind = Pointer.classify(current), let image = cache[kind] else {
            release()
            return
        }
        lastKind = kind
        let p = NSEvent.mouseLocation
        if !holdsHide && !CursorBridge.isVisible {
            release()
            return
        }
        let appeared = holdsHide && CursorBridge.isVisible
        if holdsHide && !appeared && now - hiddenAt > 0.18 { refusalCount = 0 }
        if !force && old == kind && p == previous && holdsHide && !appeared { return }
        previous = p
        var visible = false
        for (i, screen) in screens.enumerated() {
            if screen.frame.insetBy(dx: -12, dy: -12).contains(p) {
                let tile: BallTile
                if let existing = tiles[i] {
                    tile = existing
                } else {
                    tile = BallTile(screen)
                    tiles[i] = tile
                }
                tile.place(p, screen: screen, image: image)
                visible = visible || tile.panel.isVisible
            } else {
                tiles[i]?.hide()
            }
        }
        guard visible else {
            release()
            return
        }
        if appeared {
            CGDisplayShowCursor(hiddenOn)
            holdsHide = false
        }
        if !holdsHide {
            hiddenOn = CGMainDisplayID()
            if CGDisplayHideCursor(hiddenOn) == .success {
                holdsHide = true
                switches += 1
                hiddenAt = now
                if CursorBridge.isVisible {
                    release()
                    lastCheck = now
                    refusalCount = min(4, refusalCount + 1)
                    retryAt = now + min(0.46, 0.043 * Double(1 << refusalCount))
                }
            } else {
                supported = false
                release()
            }
        }
    }
    func release() {
        if holdsHide {
            CGDisplayShowCursor(hiddenOn)
            holdsHide = false
        }
        if lastKind != nil {
            for tile in tiles.values { tile.hide() }
        }
        lastKind = nil
    }
    func finish() { refresh([]) }
}
