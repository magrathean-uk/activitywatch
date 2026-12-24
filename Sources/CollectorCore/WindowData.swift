/// What a browser reports about its front tab.
public enum BrowserTab: Equatable, Sendable {
    case page(title: String, url: String?)
    case privateWindow
    /// The browser did not answer, or permission is missing.
    case unknown
}

public enum WindowData {
    /// Browsers that answer Chrome's scripting interface and report private windows.
    private static let chromeFamily: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "org.chromium.Chromium", "com.vivaldi.Vivaldi",
        "com.brave.Browser", "com.brave.Browser.beta", "com.brave.Browser.dev", "com.brave.Browser.nightly",
        "com.microsoft.edgemac", "com.microsoft.edgemac.Beta",
        "com.microsoft.edgemac.Dev", "com.microsoft.edgemac.Canary",
    ]

    /// Browsers that do not say whether a window is private.
    private static let nameOnlyBrowsers: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview",
        "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
        "net.librewolf.librewolf", "io.gitlab.librewolf-community.librewolf", "net.waterfox.waterfox", "app.zen-browser.zen",
        "net.mullvad.mullvadbrowser", "org.torproject.torbrowser",
    ]

    /// Event data for the app in front. `tab` asks a browser for its front tab
    /// and `title` reads the window title; a browser's title is never read,
    /// because it could belong to a private window.
    public static func front(_ name: String, bundle: String?,
                             tab: (String) -> BrowserTab, title: () -> String) -> [String: String] {
        if let bundle, chromeFamily.contains(bundle) { return browser(name, tab: tab(bundle)) }
        if let bundle, nameOnlyBrowsers.contains(bundle) { return app(name, title: "") }
        return app(name, title: title())
    }

    /// Event data for a normal app.
    public static func app(_ name: String, title: String) -> [String: String] {
        ["app": name, "title": title]
    }

    /// Event data for a browser. Private windows record neither app nor title.
    /// When the browser gives no answer the window might be private, so only
    /// the app name is recorded.
    public static func browser(_ name: String, tab: BrowserTab) -> [String: String] {
        switch tab {
        case .privateWindow:
            return ["app": "", "title": ""]
        case .unknown:
            return ["app": name, "title": ""]
        case let .page(title, url):
            var data = ["app": name, "title": title]
            if let url { data["url"] = url }
            return data
        }
    }
}
