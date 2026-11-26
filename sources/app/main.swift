import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    // No dock icon until the library is open.
    app.setActivationPolicy(.accessory)
    // The app only holds its delegate weakly.
    withExtendedLifetime(delegate) { app.run() }
}
