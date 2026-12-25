import AppKit

let args = Array(CommandLine.arguments.dropFirst())
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let resource = Bundle.main.resourceURL!
do {
    if args.contains("--studio") {
        app.setActivationPolicy(.regular)
        let studio = try Studio(resource)
        app.delegate = studio
        withExtendedLifetime(studio) { app.run() }
        exit(0)
    }
    let lockPath = FileManager.default.temporaryDirectory.appendingPathComponent("studio.biscuit.Doxie.lock").path
    let lockFD = open(lockPath, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard lockFD >= 0 && flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { exit(0) }
    defer { close(lockFD) }
    var tracePath: String?
    #if DOXIE_DIAGNOSTICS
        if args.first == "--trace" && args.count == 2 { tracePath = args[1] }
    #endif
    let companion = try Companion(resource, tracePath: tracePath)
    app.delegate = companion
    withExtendedLifetime(companion) { app.run() }
} catch {
    let message = "Doxie 无法启动。\n" + String(describing: error)
    FileHandle.standardError.write(Data((message + "\n").utf8))
    if args.isEmpty {
        let alert = NSAlert()
        alert.messageText = "无法启动 Doxie"
        alert.informativeText = String(describing: error)
        alert.runModal()
    }
    exit(1)
}
