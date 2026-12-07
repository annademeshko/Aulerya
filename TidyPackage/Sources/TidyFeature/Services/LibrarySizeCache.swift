import Foundation

struct MeasuredAssetSize: Codable, Equatable, Sendable {
    let modified: Date
    let width: Int
    let height: Int
    let duration: Double?
    let bytes: Int64

    init?(record: PhotoRecord, bytes: Int64) {
        guard let modified = record.modified, bytes > 0 else { return nil }
        self.modified = modified
        width = record.width
        height = record.height
        duration = record.duration
        self.bytes = bytes
    }

    func matches(_ record: PhotoRecord) -> Bool {
        record.modified == modified && record.width == width && record.height == height && record.duration == duration
    }
}

struct LibrarySizeCache: Sendable {
    let url: URL

    static func standard() -> Self? {
        guard let root = try? FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return Self(url: root.appendingPathComponent("Tidy", isDirectory: true).appendingPathComponent("asset-sizes-v1.json"))
    }

    func load() -> [String: MeasuredAssetSize] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: MeasuredAssetSize].self, from: data)) ?? [:]
    }

    func save(_ entries: [String: MeasuredAssetSize]) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(entries).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            // Cache failures must never block sorting or deletion.
        }
    }

    static func validated(_ entries: [String: MeasuredAssetSize], records: [String: PhotoRecord]) -> [String: Int64] {
        entries.reduce(into: [:]) { result, pair in
            if let record = records[pair.key], pair.value.matches(record), pair.value.bytes > 0 {
                result[pair.key] = pair.value.bytes
            }
        }
    }

    static func entries(sizes: [String: Int64], records: [String: PhotoRecord]) -> [String: MeasuredAssetSize] {
        sizes.reduce(into: [:]) { result, pair in
            if let record = records[pair.key], let entry = MeasuredAssetSize(record: record, bytes: pair.value) {
                result[pair.key] = entry
            }
        }
    }
}

// One writer per model; stale in-flight measurements cannot overwrite newer revisions.
actor LibrarySizeCacheWriter {
    private var revision = 0

    func persist(_ entries: [String: MeasuredAssetSize], revision next: Int, to cache: LibrarySizeCache) {
        guard next >= revision else { return }
        revision = next
        cache.save(entries)
    }
}
