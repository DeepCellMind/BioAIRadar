import Foundation
import Observation
import UserNotifications

/// Settings shared between Mac and iPhone through iCloud key-value storage,
/// so the phone picks up the feed address you set on the Mac (and vice versa).
enum SettingsKeys {
    static let feedURL = "feedURL"
    static let notify = "notifyOnUpdate"
    static let lastSeen = "lastSeenGeneratedAt"

    /// Replace with your repo after you push it, e.g.
    /// https://raw.githubusercontent.com/<you>/bioai-radar/main/feed/feed.json
    static let defaultFeedURL = "https://raw.githubusercontent.com/DeepCellMind/BioAIRadar/main/feed/feed.json"
}

@MainActor
@Observable
final class AppSettings {

    private let cloud = NSUbiquitousKeyValueStore.default
    private let local = UserDefaults.standard

    var feedURL: String {
        didSet { write(feedURL, forKey: SettingsKeys.feedURL) }
    }

    var notifyOnUpdate: Bool {
        didSet {
            local.set(notifyOnUpdate, forKey: SettingsKeys.notify)
            if notifyOnUpdate { Task { await Self.requestNotificationPermission() } }
        }
    }

    /// The newest feed the user has looked at, synced so "new since last visit" is the same on both devices.
    var lastSeenGeneratedAt: Date {
        didSet {
            cloud.set(lastSeenGeneratedAt.timeIntervalSince1970, forKey: SettingsKeys.lastSeen)
            local.set(lastSeenGeneratedAt.timeIntervalSince1970, forKey: SettingsKeys.lastSeen)
        }
    }

    init() {
        // Use locals: a class can't read its own properties until every stored property is set.
        let cloud = NSUbiquitousKeyValueStore.default
        let local = UserDefaults.standard
        cloud.synchronize()
        feedURL = cloud.string(forKey: SettingsKeys.feedURL)
            ?? local.string(forKey: SettingsKeys.feedURL)
            ?? SettingsKeys.defaultFeedURL
        notifyOnUpdate = local.bool(forKey: SettingsKeys.notify)
        let seen = max(cloud.double(forKey: SettingsKeys.lastSeen), local.double(forKey: SettingsKeys.lastSeen))
        lastSeenGeneratedAt = Date(timeIntervalSince1970: seen)

        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: cloud, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.pullFromCloud() }
        }
    }

    var iCloudAvailable: Bool { FileManager.default.ubiquityIdentityToken != nil }

    private func pullFromCloud() {
        if let url = cloud.string(forKey: SettingsKeys.feedURL), url != feedURL {
            feedURL = url
        }
        let seen = Date(timeIntervalSince1970: cloud.double(forKey: SettingsKeys.lastSeen))
        if seen > lastSeenGeneratedAt { lastSeenGeneratedAt = seen }
    }

    private func write(_ value: String, forKey key: String) {
        local.set(value, forKey: key)
        cloud.set(value, forKey: key)
    }

    static func requestNotificationPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
    }
}
