/// What a browser reports about its front tab.
public enum BrowserTab: Equatable, Sendable {
    case page(title: String, url: String?)
    case privateWindow
    /// The browser did not answer, or permission is missing.
    case unknown
}

public enum WindowData {
    /// Event data for a normal app.
    public static func app(_ name: String, title: String) -> [String: String] {
        ["app": name, "title": title]
    }

    /// Event data for a browser. Private windows record neither app nor title.
    /// When the browser gives no answer the window might be private, so only
    /// the app name is recorded.
    public static func browser(_ name: String, windowTitle: String, tab: BrowserTab) -> [String: String] {
        switch tab {
        case .privateWindow:
            return ["app": "", "title": ""]
        case .unknown:
            return ["app": name, "title": ""]
        case let .page(title, url):
            var data = ["app": name, "title": title.isEmpty ? windowTitle : title]
            if let url { data["url"] = url }
            return data
        }
    }
}
