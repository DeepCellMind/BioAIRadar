import Foundation
#if os(iOS)
import BackgroundTasks
#endif

/// iPhone: asks iOS to wake the app a few times a day to download the feed.
/// Mac: refreshes on a timer while the app is open (see BioAIRadarApp).
enum RefreshScheduler {
    /// Must match BGTaskSchedulerPermittedIdentifiers in Info.plist.
    static let taskID = "bioairadar.refresh"

    static func schedule() {
        #if os(iOS)
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 3600)
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }

    /// Runs inside the background task. Downloads, caches and notifies; the UI re-reads the cache when it opens.
    static func performBackgroundRefresh() async {
        schedule() // queue the next one first
        let urlString = NSUbiquitousKeyValueStore.default.string(forKey: SettingsKeys.feedURL)
            ?? UserDefaults.standard.string(forKey: SettingsKeys.feedURL)
            ?? SettingsKeys.defaultFeedURL
        guard let url = URL(string: urlString), url.scheme?.hasPrefix("http") == true else { return }
        if let feed = try? await FeedFetcher.fetchIfNewer(from: url) {
            await FeedFetcher.notifyNewFeed(feed)
        }
    }
}
