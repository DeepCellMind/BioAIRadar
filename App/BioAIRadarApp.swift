import SwiftUI
import Combine
import SwiftData

@main
struct BioAIRadarApp: App {
    @State private var store = FeedStore()
    @State private var settings = AppSettings()
    @Environment(\.scenePhase) private var scenePhase

    private let container = UserDataSchema.makeContainer()

    #if os(macOS)
    private let macTimer = Timer.publish(every: 3 * 3600, on: .main, in: .common).autoconnect()
    #endif

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(settings)
                .task { await store.refresh(from: settings.feedURL) }
                #if os(macOS)
                .frame(minWidth: 900, minHeight: 600)
                .onReceive(macTimer) { _ in
                    Task { await store.refresh(from: settings.feedURL, notify: true) }
                }
                #endif
        }
        .modelContainer(container)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                store.reloadFromDisk() // pick up anything downloaded in the background
                Task { await store.refresh(from: settings.feedURL) }
            case .background:
                RefreshScheduler.schedule()
            default:
                break
            }
        }
        #if os(iOS)
        .backgroundTask(.appRefresh(RefreshScheduler.taskID)) {
            await RefreshScheduler.performBackgroundRefresh()
        }
        #endif
        #if os(macOS)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Refresh Feed") {
                    Task { await store.refresh(from: settings.feedURL) }
                }
                .keyboardShortcut("r")
            }
        }
        #endif

        #if os(macOS)
        Settings {
            SettingsView()
                .environment(store)
                .environment(settings)
                .frame(width: 520)
                .modelContainer(container)
        }
        #endif
    }
}
