import Foundation
import Observation
import UserNotifications

/// Network + disk work for the feed. Not tied to the main actor, so background refresh can use it.
enum FeedFetcher {
    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static var cacheURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BioAIRadar", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("feed.json")
    }

    static func readCache() -> Feed? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? decoder().decode(Feed.self, from: data)
    }

    static func readBundledSeed() -> Feed? {
        guard let url = Bundle.main.url(forResource: "seed-feed", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder().decode(Feed.self, from: data)
    }

    /// Downloads the feed. Returns the feed only if it is newer than the cached one (and caches it).
    static func fetchIfNewer(from url: URL, force: Bool = false) async throws -> Feed? {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        let feed = try decoder().decode(Feed.self, from: data)
        let current = readCache() ?? readBundledSeed()
        guard force || (current.map({ feed.generatedAt > $0.generatedAt }) ?? true) else { return nil }
        try data.write(to: cacheURL, options: .atomic)
        return feed
    }

    static func notifyNewFeed(_ feed: Feed) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized,
              UserDefaults.standard.bool(forKey: SettingsKeys.notify) else { return }
        let content = UNMutableNotificationContent()
        content.title = "BioAI Radar updated"
        content.body = feed.summary
        let request = UNNotificationRequest(identifier: "feed-\(feed.generatedAt.timeIntervalSince1970)",
                                            content: content, trigger: nil)
        try? await center.add(request)
    }
}

@MainActor
@Observable
final class FeedStore {
    private(set) var feed: Feed? = nil
    private(set) var isRefreshing = false
    private(set) var lastError: String? = nil
    private(set) var lastChecked: Date? = nil

    init() {
        reloadFromDisk()
    }

    /// Cache first (latest download), bundled seed as a fallback.
    func reloadFromDisk() {
        let cached = FeedFetcher.readCache()
        let seed = FeedFetcher.readBundledSeed()
        switch (cached, seed) {
        case let (c?, s?): feed = c.generatedAt >= s.generatedAt ? c : s
        case let (c?, nil): feed = c
        case let (nil, s?): feed = s
        default: feed = nil
        }
    }

    func refresh(from urlString: String, notify: Bool = false, force: Bool = false) async {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespaces)),
              url.scheme?.hasPrefix("http") == true else {
            lastError = "Set a feed address in Settings to get daily updates."
            return
        }
        isRefreshing = true
        defer { isRefreshing = false; lastChecked = .now }
        do {
            if let newer = try await FeedFetcher.fetchIfNewer(from: url, force: force) {
                feed = newer
                if notify { await FeedFetcher.notifyNewFeed(newer) }
            }
            lastError = nil
        } catch {
            lastError = "Couldn't update: \(error.localizedDescription)"
        }
    }

    // MARK: Derived

    func digest(for capabilityID: String) -> [DigestItem] {
        feed?.digest.filter { $0.capabilityIds?.contains(capabilityID) == true } ?? []
    }

    func changes(for capabilityID: String) -> [StatusChange] {
        feed?.changes?.filter { $0.capabilityId == capabilityID } ?? []
    }

    func recentChanges(days: Int = 14) -> [StatusChange] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .distantPast
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return feed?.changes?.filter { (fmt.date(from: $0.date) ?? .distantPast) >= cutoff } ?? []
    }
}
