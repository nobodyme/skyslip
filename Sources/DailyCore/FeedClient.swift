import Foundation

/// Fetches the feed. Sends the last ETag so an unchanged feed costs an empty
/// `304 Not Modified`, and keeps the last good copy on disk so the notch still
/// works offline or when the network is slow to come back after wake.
public final class FeedClient: @unchecked Sendable {
    public enum FetchError: Error, Equatable {
        case http(Int)
    }

    public struct Result: Equatable, Sendable {
        public let feed: Feed
        /// False when the server said 304 and the cached copy was used.
        public let changed: Bool
    }

    private let url: URL
    private let session: URLSession
    private let preferences: Preferences
    private let cacheFile: URL

    public init(url: URL, preferences: Preferences, cacheDirectory: URL, session: URLSession = .shared) {
        self.url = url
        self.preferences = preferences
        self.session = session
        self.cacheFile = cacheDirectory.appendingPathComponent("latest.json")
    }

    /// The copy from the last successful fetch, if any.
    public func cached() -> Feed? {
        guard let data = try? Data(contentsOf: cacheFile) else { return nil }
        return try? Feed.decode(data)
    }

    public func fetch() async throws -> Result {
        if url.isFileURL {
            let data = try Data(contentsOf: url)
            return Result(feed: try Feed.decode(data), changed: true)
        }

        let cachedFeed = cached()
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        if let etag = preferences.etag, cachedFeed != nil {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        if status == 304, let cachedFeed {
            return Result(feed: cachedFeed, changed: false)
        }
        guard status == 200 else { throw FetchError.http(status) }

        let feed = try Feed.decode(data)
        do {
            try FileManager.default.createDirectory(at: cacheFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: cacheFile, options: .atomic)
            preferences.etag = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "ETag")
        } catch {
            // Don't store an ETag for a copy we couldn't cache on disk.
            preferences.etag = nil
        }
        return Result(feed: feed, changed: true)
    }
}
