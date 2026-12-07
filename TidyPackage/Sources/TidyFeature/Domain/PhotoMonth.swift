import Foundation

struct PhotoRecord: Identifiable, Hashable, Sendable {
    let id: String
    let date: Date?
    var width: Int = 0
    var height: Int = 0
    var modified: Date? = nil
    var favorite: Bool = false
    var duration: Double? = nil

    var isVideo: Bool { duration != nil }
    var durationLabel: String {
        let seconds = Int(max(0, duration ?? 0).rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

struct PhotoMonth: Identifiable, Hashable, Sendable {
    let date: Date?
    let photos: [PhotoRecord]

    var id: String { date.map { String($0.timeIntervalSinceReferenceDate) } ?? "undated" }

    var title: String {
        date?.formatted(.dateTime.month(.wide)) ?? "Undated"
    }

    var year: String {
        date?.formatted(.dateTime.year()) ?? "Unknown date"
    }

    static func group(_ photos: [PhotoRecord], calendar: Calendar = .current) -> [PhotoMonth] {
        let unique = photos.reduce(into: [String: PhotoRecord]()) { result, photo in
            if result[photo.id] == nil { result[photo.id] = photo }
        }
        let sorted = unique.values.sorted {
            let a = $0.date ?? .distantPast
            let b = $1.date ?? .distantPast
            return a == b ? $0.id < $1.id : a > b
        }
        let buckets = Dictionary(grouping: sorted) { photo in
            photo.date.flatMap { calendar.dateInterval(of: .month, for: $0)?.start }
        }
        return buckets.map { PhotoMonth(date: $0.key, photos: $0.value) }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }
}

// Filtering is a view-only projection; no decisions or assets are mutated.
enum LibraryPeriod: Equatable {
    case all
    case year(String)
    case month(String)

    func filter(_ months: [PhotoMonth]) -> [PhotoMonth] {
        switch self {
        case .all: months
        case .year(let year): months.filter { $0.year == year }
        case .month(let id): months.filter { $0.id == id }
        }
    }

    func title(in months: [PhotoMonth]) -> String {
        switch self {
        case .all: "All periods"
        case .year(let year): year
        case .month(let id):
            months.first(where: { $0.id == id }).map { "\($0.title) \($0.year)" } ?? "Selected month"
        }
    }
}
