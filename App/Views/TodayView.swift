import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(FeedStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Query private var readMarks: [ReadMark]

    var body: some View {
        Group {
            if let feed = store.feed {
                content(feed)
            } else {
                EmptyFeedView()
            }
        }
        .navigationTitle("Today")
        .toolbar { SettingsToolbarItem() }
        .refreshable { await store.refresh(from: settings.feedURL) }
        .onDisappear {
            if let generated = store.feed?.generatedAt, generated > settings.lastSeenGeneratedAt {
                settings.lastSeenGeneratedAt = generated
            }
        }
    }

    private func content(_ feed: Feed) -> some View {
        let read = Set(readMarks.map(\.itemID))
        let changes = store.recentChanges(days: 14)
        let grouped = Dictionary(grouping: feed.digest.prefix(120)) { $0.date ?? "Undated" }
        let days = grouped.keys.sorted(by: >)

        return List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Updated \(feed.generatedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                        if feed.generatedAt > settings.lastSeenGeneratedAt {
                            Text("NEW").font(.caption2.bold()).foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.tint, in: Capsule())
                        }
                        Spacer()
                        if store.isRefreshing { ProgressView().controlSize(.small) }
                    }
                    Text(feed.summary).font(.body)
                    StatusCountsBar(feed: feed)
                }
                .padding(.vertical, 4)
                if let error = store.lastError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
            }

            if !changes.isEmpty {
                Section("Status changes (last 14 days)") {
                    ForEach(changes) { change in
                        NavigationLink(value: change.capabilityId) {
                            ChangeRow(change: change)
                        }
                    }
                }
            }

            ForEach(days, id: \.self) { day in
                Section(day.prettyDay) {
                    ForEach(grouped[day] ?? []) { item in
                        Button {
                            UserDataActions.markRead(item.id, in: context)
                            if let link = item.link { openURL(link) }
                        } label: {
                            DigestRow(item: item, isUnread: !read.contains(item.id))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            SaveButton(id: item.id, kind: "digest", title: item.title, url: item.url)
                            if let link = item.link {
                                ShareLink(item: link)
                            }
                        }
                        #if os(iOS)
                        .swipeActions {
                            SaveButton(id: item.id, kind: "digest", title: item.title, url: item.url)
                                .tint(.indigo)
                        }
                        #endif
                    }
                }
            }
        }
        .navigationDestination(for: String.self) { id in
            CapabilityDetailView(capabilityID: id)
        }
    }
}

struct ChangeRow: View {
    let change: StatusChange

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(change.title).font(.body.weight(.medium))
            HStack(spacing: 6) {
                if let from = change.from {
                    StatusBadge(status: from, compact: true)
                    Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("New").font(.caption2.bold()).foregroundStyle(.secondary)
                }
                StatusBadge(status: change.to, compact: true)
                Spacer()
                Text(change.date.prettyDay).font(.caption).foregroundStyle(.tertiary)
            }
            if let reason = change.reason, !reason.isEmpty {
                Text(reason).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
