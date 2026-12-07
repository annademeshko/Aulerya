import Foundation

struct MediaAlbum: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let assetIDs: [String]
    var isActuallyEmpty = false
    var coverID: String? { assetIDs.first }
}

struct MediaSizeSummary: Equatable, Sendable {
    var bytes: Int64 = 0
    var known = 0
    var total = 0
    var text: String {
        if total == 0 { return ByteCountFormatter.string(fromByteCount: 0, countStyle: .file) }
        guard known > 0 else { return "Size unavailable" }
        return (known < total ? "≥ " : "") + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
    static func summarize(_ ids: [String], sizes: [String: Int64]) -> Self {
        let unique = Set(ids)
        let values = unique.compactMap { sizes[$0] }
        return Self(bytes: values.reduce(0, +), known: values.count, total: unique.count)
    }
}

struct LibraryMetadata: Sendable {
    var sizes: [String: Int64] = [:]
    var albums: [MediaAlbum] = []
    static let largeThreshold: Int64 = 10_000_000
}

struct MediaCollection: Hashable {
    let title: String
    let ids: [String]
}

// A comparison of media resource sizes and free disk space, not a disk partition.
struct StorageComparison: Sendable {
    let photos: Int64
    let videos: Int64
    let available: Int64?

    var fractions: [Double]? {
        guard let available, available >= 0, photos >= 0, videos >= 0 else { return nil }
        let values = [Double(photos), Double(videos), Double(available)]
        let total = values.reduce(0, +)
        guard total > 0 else { return nil }
        return values.map { $0 / total }
    }
}

enum DeviceFreeSpace {
    nonisolated static func read() -> Int64? {
        // Required reason 85F4.1: display disk space to the device user.
        guard let values = try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeAvailableCapacityKey]),
              let free = values.volumeAvailableCapacity, free >= 0 else { return nil }
        return Int64(free)
    }
}
