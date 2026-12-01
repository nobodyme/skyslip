import Foundation

/// The facts a bug report needs that people can't easily look up themselves.
/// They go into the repo's bug form (`.github/ISSUE_TEMPLATE/bug.yml`) as URL
/// query items, one per field `id`, so the form opens already filled in.
/// Nothing is sent anywhere until the person submits the issue on GitHub.
public struct BugReport: Equatable, Sendable {
    public var appVersion: String
    public var macOS: String
    public var chip: String
    public var hasNotch: Bool

    public init(appVersion: String, macOS: String, chip: String, hasNotch: Bool) {
        self.appVersion = appVersion
        self.macOS = macOS
        self.chip = chip
        self.hasNotch = hasNotch
    }

    /// `<repository>/issues/new?template=bug.yml&version=…&macos=…&mac=…&notch=…`
    public func url(repository: URL) -> URL {
        var components = URLComponents(
            url: repository.appendingPathComponent("issues/new"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "template", value: "bug.yml"),
            URLQueryItem(name: "version", value: appVersion),
            URLQueryItem(name: "macos", value: macOS),
            URLQueryItem(name: "mac", value: chip),
            URLQueryItem(name: "notch", value: hasNotch ? "Yes" : "No"),
        ]
        return components.url!
    }

    /// "Apple silicon" or "Intel", for the Mac itself rather than this process,
    /// so a copy running under Rosetta still reports Apple silicon.
    public static var currentChip: String {
        var isARM: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let found = sysctlbyname("hw.optional.arm64", &isARM, &size, nil, 0) == 0
        return found && isARM == 1 ? "Apple silicon" : "Intel"
    }

    /// "14.6.1 (23G93)", from "Version 14.6.1 (Build 23G93)".
    public static var currentMacOS: String {
        ProcessInfo.processInfo.operatingSystemVersionString
            .replacingOccurrences(of: "Version ", with: "")
            .replacingOccurrences(of: "Build ", with: "")
    }
}
