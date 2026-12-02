import Foundation

/// What the app says about itself, read from its Info.plist, so renaming the
/// product or moving its pages is a change to Support/Info.plist, not to the code.
enum Product {
    private static func string(_ key: String) -> String? {
        Bundle.main.object(forInfoDictionaryKey: key) as? String
    }

    /// `CFBundleName`.
    static let name = string("CFBundleName") ?? "Daily"

    /// `CFBundleShortVersionString`, which `scripts/bundle.sh` stamps at release.
    static let version = string("CFBundleShortVersionString") ?? "dev"

    /// The GitHub repo, where bug reports go (`DailyRepositoryURL`).
    static let repository = string("DailyRepositoryURL").flatMap(URL.init(string:))

    /// The product page on the blog (`DailyProductPageURL`).
    static let productPage = string("DailyProductPageURL").flatMap(URL.init(string:))
}
