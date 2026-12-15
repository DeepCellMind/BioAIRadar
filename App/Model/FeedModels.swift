import Foundation

/// How far AI has come on a given bioinformatics task.
enum CapabilityStatus: String, Codable, CaseIterable, Identifiable, Comparable {
    case routine, works, emerging, notYet

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = CapabilityStatus(rawValue: raw) ?? .emerging
    }

    var label: String {
        switch self {
        case .routine: "Routine"
        case .works: "Works"
        case .emerging: "Emerging"
        case .notYet: "Not yet"
        }
    }

    var symbol: String {
        switch self {
        case .routine: "checkmark.seal.fill"
        case .works: "checkmark.circle"
        case .emerging: "sparkles"
        case .notYet: "xmark.octagon"
        }
    }

    var blurb: String {
        switch self {
        case .routine: "Solved well enough for everyday use"
        case .works: "Useful in practice, check the output"
        case .emerging: "Shown in papers, not yet reliable"
        case .notYet: "Open problem, AI not there yet"
        }
    }

    private var order: Int {
        switch self {
        case .routine: 0
        case .works: 1
        case .emerging: 2
        case .notYet: 3
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.order < rhs.order }
}

struct Feed: Codable {
    var schemaVersion: Int
    var generatedAt: Date
    var summary: String
    var statusLegend: [String: String]?
    var areas: [Area]
    var tools: [Tool]
    var digest: [DigestItem]
    var changes: [StatusChange]?

    var allCapabilities: [Capability] { areas.flatMap(\.capabilities) }

    func capability(_ id: String) -> Capability? {
        allCapabilities.first { $0.id == id }
    }

    func area(containing capabilityID: String) -> Area? {
        areas.first { $0.capabilities.contains { $0.id == capabilityID } }
    }

    func area(_ id: String) -> Area? { areas.first { $0.id == id } }

    func capabilities(with status: CapabilityStatus) -> [Capability] {
        allCapabilities.filter { $0.status == status }
    }
}

struct Area: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var symbol: String?
    var capabilities: [Capability]
}

struct Capability: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var status: CapabilityStatus
    var detail: String
    var tools: [String]?
    var lastChanged: String?
    var evidence: [Evidence]?
}

struct Evidence: Codable, Hashable, Identifiable {
    var title: String
    var url: String
    var date: String?

    var id: String { url }
    var link: URL? { URL(string: url) }
}

struct Tool: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var org: String?
    var category: String?
    var access: String?
    var url: String?
    var github: String?
    var lastRelease: String?

    var link: URL? { url.flatMap(URL.init(string:)) }
}

struct DigestItem: Codable, Identifiable, Hashable {
    var id: String
    var date: String?
    var kind: String?
    var title: String
    var summary: String?
    var url: String?
    var source: String?
    var areaIds: [String]?
    var capabilityIds: [String]?

    var link: URL? { url.flatMap(URL.init(string:)) }

    var kindSymbol: String {
        switch kind {
        case "release": "shippingbox"
        case "benchmark": "chart.bar.xaxis"
        case "news": "newspaper"
        default: "doc.text"
        }
    }
}

struct StatusChange: Codable, Identifiable, Hashable {
    var date: String
    var capabilityId: String
    var title: String
    var from: CapabilityStatus?
    var to: CapabilityStatus
    var reason: String?

    var id: String { "\(date)|\(capabilityId)|\(to.rawValue)" }
}

extension String {
    /// "2026-12-10" -> "Dec 10, 2026"; returns self if it isn't an ISO day.
    var prettyDay: String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: self) else { return self }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}
