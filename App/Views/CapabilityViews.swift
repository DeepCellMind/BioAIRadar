import SwiftUI
import SwiftData

/// The core question: what can AI do in bioinformatics today, and what not yet?
struct CanCantView: View {
    @Environment(FeedStore.self) private var store
    @Environment(AppSettings.self) private var settings

    private struct StatusGroup: Identifiable {
        let title: String
        let note: String
        let statuses: [CapabilityStatus]
        var id: String { title }
    }

    private let groups = [
        StatusGroup(title: "AI can do this now", note: "Routine or working with caveats", statuses: [.routine, .works]),
        StatusGroup(title: "Just becoming possible", note: "Demonstrated, not yet reliable or widely available", statuses: [.emerging]),
        StatusGroup(title: "Not yet done", note: "Open problems as of the latest update", statuses: [.notYet]),
    ]

    var body: some View {
        Group {
            if let feed = store.feed {
                List {
                    ForEach(groups) { group in
                        let caps = feed.allCapabilities
                            .filter { group.statuses.contains($0.status) }
                            .sorted { ($0.status, $0.title) < ($1.status, $1.title) }
                        Section {
                            ForEach(caps) { cap in
                                NavigationLink(value: cap.id) {
                                    CapabilityRow(capability: cap, areaName: feed.area(containing: cap.id)?.name)
                                }
                            }
                        } header: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.title)
                                Text(group.note).font(.caption).foregroundStyle(.secondary).textCase(nil)
                            }
                        }
                    }
                }
                .navigationDestination(for: String.self) { CapabilityDetailView(capabilityID: $0) }
            } else {
                EmptyFeedView()
            }
        }
        .navigationTitle("Can & Can't")
        .toolbar { SettingsToolbarItem() }
        .refreshable { await store.refresh(from: settings.feedURL) }
    }
}

struct CapabilityMapView: View {
    @Environment(FeedStore.self) private var store
    @State private var filter: CapabilityStatus?
    @State private var search = ""

    var body: some View {
        Group {
            if let feed = store.feed {
                List {
                    Section {
                        Picker("Status", selection: $filter) {
                            Text("All").tag(CapabilityStatus?.none)
                            ForEach(CapabilityStatus.allCases) { Text($0.label).tag(Optional($0)) }
                        }
                        .pickerStyle(.segmented)
                    }
                    ForEach(feed.areas) { area in
                        let caps = area.capabilities.filter(matches)
                        if !caps.isEmpty {
                            Section {
                                ForEach(caps) { cap in
                                    NavigationLink(value: cap.id) { CapabilityRow(capability: cap) }
                                }
                            } header: {
                                Label(area.name, systemImage: area.symbol ?? "circle.grid.2x2")
                            }
                        }
                    }
                }
                .searchable(text: $search, prompt: "Search capabilities and tools")
                .navigationDestination(for: String.self) { CapabilityDetailView(capabilityID: $0) }
            } else {
                EmptyFeedView()
            }
        }
        .navigationTitle("Capability Map")
        .toolbar { SettingsToolbarItem() }
    }

    private func matches(_ cap: Capability) -> Bool {
        if let filter, cap.status != filter { return false }
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        return cap.title.localizedCaseInsensitiveContains(q)
            || cap.detail.localizedCaseInsensitiveContains(q)
            || (cap.tools ?? []).contains { $0.localizedCaseInsensitiveContains(q) }
    }
}

struct CapabilityDetailView: View {
    let capabilityID: String

    @Environment(FeedStore.self) private var store
    @Environment(\.modelContext) private var context
    @State private var noteText = ""
    @State private var noteLoaded = false

    var body: some View {
        if let feed = store.feed, let cap = feed.capability(capabilityID) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            StatusBadge(status: cap.status)
                            if let area = feed.area(containing: cap.id) {
                                Text(area.name).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Text(cap.title).font(.title2.weight(.semibold))
                        Text(cap.status.blurb).font(.caption).foregroundStyle(.secondary)
                        Text(cap.detail).font(.body).padding(.top, 2)
                        if let changed = cap.lastChanged {
                            Text("Last changed \(changed.prettyDay)").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 4)
                    if let tools = cap.tools, !tools.isEmpty {
                        ToolChips(tools: tools)
                    }
                }

                if let evidence = cap.evidence, !evidence.isEmpty {
                    Section("Evidence") {
                        ForEach(evidence) { ev in
                            if let link = ev.link {
                                Link(destination: link) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(ev.title)
                                        if let date = ev.date {
                                            Text(date.prettyDay).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                let history = store.changes(for: cap.id)
                if !history.isEmpty {
                    Section("Status history") {
                        ForEach(history) { ChangeRow(change: $0) }
                    }
                }

                let related = store.digest(for: cap.id)
                if !related.isEmpty {
                    Section("Related news") {
                        ForEach(related) { item in
                            if let link = item.link {
                                Link(destination: link) { DigestRow(item: item) }.buttonStyle(.plain)
                            } else {
                                DigestRow(item: item)
                            }
                        }
                    }
                }

                Section {
                    TextEditor(text: $noteText)
                        .frame(minHeight: 110)
                        .onChange(of: noteText) { _, newValue in
                            guard noteLoaded else { return }
                            UserDataActions.saveNote(newValue, for: cap.id, in: context)
                        }
                } header: {
                    Text("My notes")
                } footer: {
                    Text("Synced to your other devices through iCloud.")
                }
            }
            .navigationTitle(cap.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem {
                    SaveButton(id: cap.id, kind: "capability", title: cap.title, url: cap.evidence?.first?.url)
                }
            }
            .task(id: capabilityID) {
                noteLoaded = false
                noteText = UserDataActions.note(for: capabilityID, in: context)?.text ?? ""
                noteLoaded = true
            }
        } else {
            ContentUnavailableView("Not in the current feed", systemImage: "questionmark.circle")
        }
    }
}
