import AppKit
import ApplicationServices
import CollectorCore
import ScriptingBridge

@objc private protocol ChromeTab {
    @objc optional var URL: String { get }
    @objc optional var title: String { get }
}
@objc private protocol ChromeWindow {
    @objc optional var activeTab: ChromeTab { get }
    @objc optional var mode: String { get }
}
@objc private protocol ChromeApplication {
    @objc optional func windows() -> [ChromeWindow]
}
extension SBObject: ChromeTab, ChromeWindow {}
extension SBApplication: ChromeApplication {}

/// Reads the app in front, its window title and, for Chrome, the front tab.
@MainActor
final class Frontmost {
    /// Browsers that answer Chrome's scripting interface and report private windows.
    private static let chromeFamily: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "org.chromium.Chromium", "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi",
    ]
    /// A frozen app must not freeze the collector.
    private static let replyLimit: Float = 1

    private var asked: Set<String> = []

    func read() -> [String: String]? {
        guard let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated else { return nil }
        let name = app.localizedName ?? app.bundleIdentifier ?? ""
        let title = windowTitle(of: app)
        guard let bundle = app.bundleIdentifier, Self.chromeFamily.contains(bundle) else {
            return WindowData.app(name, title: title)
        }
        return WindowData.browser(name, windowTitle: title, tab: chromeTab(app, bundle: bundle))
    }

    private func windowTitle(of app: NSRunningApplication) -> String {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, Self.replyLimit)
        guard let window = attribute(element, kAXFocusedWindowAttribute),
              CFGetTypeID(window) == AXUIElementGetTypeID() else { return "" }
        let windowElement = window as! AXUIElement
        AXUIElementSetMessagingTimeout(windowElement, Self.replyLimit)
        guard let title = attribute(windowElement, kAXTitleAttribute),
              CFGetTypeID(title) == CFStringGetTypeID() else { return "" }
        return title as! CFString as String
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private func chromeTab(_ app: NSRunningApplication, bundle: String) -> BrowserTab {
        guard mayAutomate(bundle) else { return .unknown }
        // Addressing the process, not the bundle, cannot relaunch a browser that just quit.
        guard let browser = SBApplication(processIdentifier: app.processIdentifier) else { return .unknown }
        browser.timeout = Int(Self.replyLimit * 60)  // in ticks
        guard let window = (browser as ChromeApplication).windows?().first,
              let mode = window.mode, !mode.isEmpty else { return .unknown }
        if mode == "incognito" { return .privateWindow }
        guard let tab = window.activeTab else { return .unknown }
        return .page(title: tab.title ?? "", url: tab.URL)
    }

    /// The first request for a browser shows the system's question. It runs in
    /// the background because the call waits until the question is answered.
    private func mayAutomate(_ bundle: String) -> Bool {
        if automationStatus(bundle, ask: false) == noErr { return true }
        if asked.insert(bundle).inserted {
            log("asking for permission to read tabs from \(bundle)")
            Task.detached { log("permission for \(bundle): \(automationStatus(bundle, ask: true))") }
        }
        return false
    }
}

private func automationStatus(_ bundle: String, ask: Bool) -> OSStatus {
    let target = NSAppleEventDescriptor(bundleIdentifier: bundle)
    guard let descriptor = target.aeDesc else { return OSStatus(procNotFound) }
    return AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, ask)
}
