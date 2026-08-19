import AppKit

// A plain AppKit entry point: the app is window-driven and launches from Finder
// with file arguments, which `NSApplicationDelegateAdaptor` handles awkwardly.
let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
