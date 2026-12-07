import Foundation

struct PendingDeletion: Codable, Equatable, Sendable {
    let monthID: String
    let assetIDs: [String]
}

struct ProgressSnapshot: Codable, Equatable, Sendable {
    var version = 1
    var sessions: [String: SortingSession] = [:]
    var pending: PendingDeletion?
    var confirmedDeleted = 0
    var measuredDeletedBytes: Int64? = nil
    var measuredDeletedCount: Int? = nil
    var duplicateChoices: [String: Set<String>]? = nil

    mutating func finishConfirmed(_ operation: PendingDeletion) {
        guard pending == operation else { return }
        let ids = Set(operation.assetIDs)
        for key in Array(sessions.keys) { sessions[key]?.confirmDeleted(ids) }
        if var choices = duplicateChoices {
            for key in Array(choices.keys) { choices[key]?.subtract(ids) }
            duplicateChoices = choices
        }
        confirmedDeleted += ids.count
        pending = nil
    }
}

struct ProgressStore: Sendable {
    let url: URL

    static func standard() throws -> Self {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return Self(url: root.appendingPathComponent("Tidy", isDirectory: true).appendingPathComponent("progress-v1.json"))
    }

    func load() throws -> ProgressSnapshot {
        guard FileManager.default.fileExists(atPath: url.path) else { return ProgressSnapshot() }
        return try decode(Data(contentsOf: url))
    }

    private func decode(_ data: Data) throws -> ProgressSnapshot {
        struct Schema: Decodable { let version: Int }
        let schema = try JSONDecoder().decode(Schema.self, from: data)
        guard schema.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
        return try JSONDecoder().decode(ProgressSnapshot.self, from: data)
    }

    // Only malformed snapshots are recoverable here. Preserve the original
    // before replacing it. A newer schema or an I/O failure is not corruption.
    func recoverMalformedSnapshot() throws {
        let data = try Data(contentsOf: url)
        do {
            _ = try decode(data)
        } catch is DecodingError {
            let backup = url.deletingLastPathComponent()
                .appendingPathComponent("progress-recovery-\(UUID().uuidString).json")
            try data.write(to: backup, options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
            try save(ProgressSnapshot())
            return
        }
        throw CocoaError(.fileReadUnknown)
    }

    func save(_ snapshot: ProgressSnapshot) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
