import SwiftUI
import SwiftData

struct ToolsView: View {
    @Environment(FeedStore.self) private var store
    @State private var search = ""

    var body: some View {
        Group {
            if let feed = store.feed {
                let tools = feed.tools.filter {
                    search.isEmpty
                        || $0.name.localizedCaseInsensitiveContains(search)
                        || ($0.org ?? "").localizedCaseInsensitiveContains(search)
                }
                let grouped = Dictionary(grouping: tools) { $0.category ?? "Other" }
                List {
                    ForEach(grouped.keys.sorted(), id: \.self) { category in
                        Section(category) {
                            ForEach(grouped[category] ?? []) { ToolRow(tool: $0) }
                        }
                    }
                }
                .searchable(text: $search, prompt: "Search tools")
            } else {
                EmptyFeedView()
            }
        }
        .navigationTitle("Tools")
        .toolbar { SettingsToolbarItem() }
    }
}

struct ToolRow: View {
    let tool: Tool

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(tool.name).font(.body.weight(.medium))
                Text([tool.org, tool.access].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if let release = tool.lastRelease {
                    Text("Latest release \(release.prettyDay)").font(.caption).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            if let link = tool.link {
                Link(destination: link) { Image(systemName: "arrow.up.right.square") }
                    .accessibilityLabel("Open \(tool.name)")
            }
        }
        .contextMenu {
            SaveButton(id: "tool.\(tool.id)", kind: "tool", title: tool.name, url: tool.url)
        }
    }
}

struct SavedView: View {
    @Environment(\.modelContext) private var context
    @Environment(FeedStore.self) private var store
    @Query(sort: \SavedItem.savedAt, order: .reverse) private var saved: [SavedItem]
    @Query(sort: \Note.updatedAt, order: .reverse) private var notes: [Note]

    var body: some View {
        List {
            Section("Bookmarks") {
                if saved.isEmpty {
                    Text("Save items from Today, the Capability Map or Tools. They sync through iCloud.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(uniqueSaved) { item in
                    savedRow(item)
                }
                .onDelete { offsets in
                    for i in offsets { context.delete(uniqueSaved[i]) }
                    try? context.save()
                }
            }
            let nonEmptyNotes = notes.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            if !nonEmptyNotes.isEmpty {
                Section("Notes") {
                    ForEach(nonEmptyNotes) { note in
                        NavigationLink(value: note.capabilityID) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(store.feed?.capability(note.capabilityID)?.title ?? note.capabilityID)
                                    .font(.body.weight(.medium))
                                Text(note.text).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Saved")
        .navigationDestination(for: String.self) { CapabilityDetailView(capabilityID: $0) }
        .toolbar { SettingsToolbarItem() }
    }

    /// iCloud can briefly create duplicates when two devices save the same item; show one.
    private var uniqueSaved: [SavedItem] {
        var seen = Set<String>()
        return saved.filter { seen.insert($0.itemID).inserted }
    }

    @ViewBuilder
    private func savedRow(_ item: SavedItem) -> some View {
        let label = VStack(alignment: .leading, spacing: 2) {
            Text(item.title)
            Text(item.kind.capitalized).font(.caption).foregroundStyle(.secondary)
        }
        if item.kind == "capability" {
            NavigationLink(value: item.itemID) { label }
        } else if let url = item.url.flatMap(URL.init(string:)) {
            Link(destination: url) { label }.buttonStyle(.plain)
        } else {
            label
        }
    }
}

struct SettingsView: View {
    @Environment(FeedStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var draftURL = ""

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                TextField("https://raw.githubusercontent.com/…/feed/feed.json", text: $draftURL)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .onSubmit(apply)
                HStack {
                    Button("Save & refresh", action: apply)
                    Spacer()
                    if store.isRefreshing { ProgressView().controlSize(.small) }
                }
                if let error = store.lastError {
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
            } header: {
                Text("Daily feed")
            } footer: {
                Text("The address of feed.json in your GitHub repo. Set it once; it syncs to your other devices through iCloud.")
            }

            Section("Status") {
                LabeledContent("Feed generated", value: store.feed?.generatedAt.formatted() ?? "—")
                LabeledContent("Last checked", value: store.lastChecked?.formatted() ?? "—")
                LabeledContent("iCloud", value: settings.iCloudAvailable ? "Signed in, syncing" : "Not signed in (data stays on this device)")
            }

            Section {
                Toggle("Notify me when a new update arrives", isOn: $settings.notifyOnUpdate)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .onAppear { draftURL = settings.feedURL }
        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        #endif
    }

    private func apply() {
        settings.feedURL = draftURL.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { await store.refresh(from: settings.feedURL, force: true) }
    }
}
