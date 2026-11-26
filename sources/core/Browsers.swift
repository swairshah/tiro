import Foundation

public enum Browsers {
    /// Take AppleScript's "URL of active tab of front window".
    public static let chromium = [
        "com.google.Chrome", "com.google.Chrome.canary", "com.google.Chrome.beta", "com.brave.Browser", "com.microsoft.edgemac",
        "company.thebrowser.Browser", "company.thebrowser.dia", "com.vivaldi.Vivaldi", "org.chromium.Chromium", "com.operasoftware.Opera", "ai.perplexity.comet",
    ]
    public static let safari = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]
    private static let gecko = ["org.mozilla.firefox", "org.mozilla.nightly", "org.mozilla.firefoxdeveloperedition", "app.zen-browser.zen"]

    public static func isBrowser(_ bundle: String?) -> Bool {
        guard let bundle else { return false }
        return chromium.contains(bundle) || safari.contains(bundle) || gecko.contains(bundle)
            // Web apps installed from Chrome: "com.google.Chrome.app.…"
            || bundle.hasPrefix("com.google.Chrome.app.")
    }
}
