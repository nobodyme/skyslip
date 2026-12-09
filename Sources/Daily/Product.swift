import DailyCore
import Foundation

/// What the app says about itself, read from its Info.plist, so renaming the
/// product or moving its pages is a change to Support/Info.plist, not to the code.
enum Product {
    private static func string(_ key: String) -> String? {
        Bundle.main.object(forInfoDictionaryKey: key) as? String
    }

    private static func httpsURL(_ key: String) -> URL? {
        string(key).flatMap(URL.init(string:)).flatMap { $0.isSafeHTTPS ? $0 : nil }
    }

    /// `CFBundleName`.
    static let name = string("CFBundleName") ?? "Daily"

    /// `CFBundleShortVersionString`, which `scripts/bundle.sh` stamps at release.
    static let version = string("CFBundleShortVersionString") ?? "dev"

    /// The GitHub repo, where bug reports go (`DailyRepositoryURL`).
    static let repository = httpsURL("DailyRepositoryURL")

    /// The product page on the blog (`DailyProductPageURL`).
    static let productPage = httpsURL("DailyProductPageURL")
}
