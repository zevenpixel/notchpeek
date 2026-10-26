import AppKit

// Top-level code runs in a nonisolated context in Swift 6, while AppDelegate is @MainActor.
// The main thread is already the main actor, so using assumeIsolated is safe.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // no Dock icon
    app.run() // blocks until the app quits, so the delegate stays alive
}
