import Foundation

/// The name people see, read from the app's Info.plist (`CFBundleName`), so
/// renaming the product is a change to Support/Info.plist, not to the code.
enum Product {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Daily"
}
