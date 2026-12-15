import SwiftUI
import SwiftData

extension CapabilityStatus {
    var color: Color {
        switch self {
        case .routine: .green
        case .works: .teal
        case .emerging: .orange
        case .notYet: .red
        }
    }
}

struct StatusBadge: View {
    let status: CapabilityStatus
    var compact = false

    var body: some View {
        Label(status.label, systemImage: status.symbol)
            .labelStyle(.titleAndIcon)
            .font(compact ? .caption2.weight(.semibold) : .caption.weight(.semibold))
            .padding(.horizontal, compact ? 6 : 8)
            .padding(.vertical, compact ? 2 : 4)
            .foregroundStyle(status.color)
            .background(status.color.opacity(0.14), in: Capsule())
            .accessibilityLabel("Status: \(status.label)")
    }
}

struct StatusCountsBar: View {
    let feed: Feed

    var body: some View {
        HStack(spacing: 8) {
            ForEach(CapabilityStatus.allCases) { status in
                let count = feed.capabilities(with: status).count
                VStack(spacing: 2) {
                    Text("\(count)").font(.title2.weight(.bold)).foregroundStyle(status.color)
                    Text(status.label).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(status.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }
}

struct CapabilityRow: View {
    let capability: Capability
    var areaName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(capability.title).font(.body.weight(.medium))
                Spacer(minLength: 8)
                StatusBadge(status: capability.status, compact: true)
            }
            if let areaName {
                Text(areaName).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

struct DigestRow: View {
    let item: DigestItem
    var isUnread = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: item.kindSymbol)
                .foregroundStyle(.tint)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if isUnread {
                        Circle().fill(.tint).frame(width: 7, height: 7)
                            .accessibilityLabel("New")
                    }
                    Text(item.title).font(.body.weight(.medium))
                }
                if let summary = item.summary, !summary.isEmpty {
                    Text(summary).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                }
                Text([item.source, item.date?.prettyDay].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Bookmark button backed by the iCloud-synced SavedItem store.
struct SaveButton: View {
    let id: String
    let kind: String
    let title: String
    let url: String?

    @Environment(\.modelContext) private var context
    @Query private var saved: [SavedItem]

    init(id: String, kind: String, title: String, url: String?) {
        self.id = id
        self.kind = kind
        self.title = title
        self.url = url
        let target = id
        _saved = Query(filter: #Predicate<SavedItem> { $0.itemID == target })
    }

    var body: some View {
        let isSaved = !saved.isEmpty
        Button {
            UserDataActions.toggleSaved(id: id, kind: kind, title: title, url: url, in: context)
        } label: {
            Label(isSaved ? "Saved" : "Save", systemImage: isSaved ? "bookmark.fill" : "bookmark")
        }
    }
}

struct ToolChips: View {
    let tools: [String]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tools, id: \.self) { tool in
                    Text(tool)
                        .font(.caption)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.quaternary, in: Capsule())
                }
            }
        }
    }
}

struct EmptyFeedView: View {
    var body: some View {
        ContentUnavailableView("No feed yet",
                               systemImage: "antenna.radiowaves.left.and.right",
                               description: Text("Add your feed address in Settings."))
    }
}
