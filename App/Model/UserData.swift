import Foundation
import SwiftData

// Personal data that syncs through iCloud (CloudKit private database).
// CloudKit rules: every property needs a default value, and no @Attribute(.unique).

@Model
final class SavedItem {
    var itemID: String = ""
    /// "capability", "digest" or "tool"
    var kind: String = ""
    var title: String = ""
    var url: String?
    var savedAt: Date = Date.now

    init(itemID: String, kind: String, title: String, url: String?) {
        self.itemID = itemID
        self.kind = kind
        self.title = title
        self.url = url
        self.savedAt = .now
    }
}

@Model
final class Note {
    var capabilityID: String = ""
    var text: String = ""
    var updatedAt: Date = Date.now

    init(capabilityID: String, text: String) {
        self.capabilityID = capabilityID
        self.text = text
        self.updatedAt = .now
    }
}

@Model
final class ReadMark {
    var itemID: String = ""
    var readAt: Date = Date.now

    init(itemID: String) {
        self.itemID = itemID
        self.readAt = .now
    }
}

enum UserDataSchema {
    static let models: [any PersistentModel.Type] = [SavedItem.self, Note.self, ReadMark.self]

    /// iCloud-synced container; falls back to on-device storage if iCloud isn't set up.
    static func makeContainer() -> ModelContainer {
        let schema = Schema(models)
        do {
            let cloud = ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)
            return try ModelContainer(for: schema, configurations: cloud)
        } catch {
            print("iCloud store unavailable (\(error)); using local store")
            let local = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
            return try! ModelContainer(for: schema, configurations: local)
        }
    }
}

@MainActor
enum UserDataActions {
    static func isSaved(_ id: String, in context: ModelContext) -> Bool {
        let target = id
        let descriptor = FetchDescriptor<SavedItem>(predicate: #Predicate { $0.itemID == target })
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    static func toggleSaved(id: String, kind: String, title: String, url: String?, in context: ModelContext) {
        let target = id
        let descriptor = FetchDescriptor<SavedItem>(predicate: #Predicate { $0.itemID == target })
        let existing = (try? context.fetch(descriptor)) ?? []
        if existing.isEmpty {
            context.insert(SavedItem(itemID: id, kind: kind, title: title, url: url))
        } else {
            for item in existing { context.delete(item) } // also clears sync duplicates
        }
        try? context.save()
    }

    static func markRead(_ id: String, in context: ModelContext) {
        let target = id
        let descriptor = FetchDescriptor<ReadMark>(predicate: #Predicate { $0.itemID == target })
        guard ((try? context.fetchCount(descriptor)) ?? 0) == 0 else { return }
        context.insert(ReadMark(itemID: id))
        try? context.save()
    }

    static func note(for capabilityID: String, in context: ModelContext) -> Note? {
        let target = capabilityID
        var descriptor = FetchDescriptor<Note>(
            predicate: #Predicate { $0.capabilityID == target },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    static func saveNote(_ text: String, for capabilityID: String, in context: ModelContext) {
        if let note = note(for: capabilityID, in: context) {
            note.text = text
            note.updatedAt = .now
        } else if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            context.insert(Note(capabilityID: capabilityID, text: text))
        }
        try? context.save()
    }
}
