import Foundation

enum AppLinks {
    static let supportEmail = "zhengxj27@gmail.com"
    static let siteBase = URL(string: "https://skylinesage.github.io/VideoCompressor/")!
    /// Apple's standard license agreement, used as the Terms of Use for subscriptions.
    static let termsOfUse = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    static var supportPage: URL { page("") }
    static var privacyPolicy: URL { page("privacy/") }

    /// Site pages exist in English (root), Japanese (`ja/`), and Simplified Chinese (`zh/`).
    private static func page(_ path: String) -> URL {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let prefix = language.hasPrefix("ja") ? "ja/" : (language.hasPrefix("zh") ? "zh/" : "")
        return siteBase.appending(path: prefix + path, directoryHint: .isDirectory)
    }
}
