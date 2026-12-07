import Foundation

public struct SortingSession: Equatable, Codable, Sendable {
    public enum Decision: String, Codable, Sendable {
        case keep
        case queuedForDeletion
    }

    public private(set) var assetIDs: [String]
    private var recorded: [String: Decision] = [:]
    private var history: [String] = []

    public init(assetIDs: [String]) {
        var seen = Set<String>()
        self.assetIDs = assetIDs.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    // A view-only collection projection: decisions already belong to the
    // canonical month/video sessions. Do not replay them one at a time.
    init(assetIDs: [String], decisions: [String: Decision]) {
        self.init(assetIDs: assetIDs)
        let visible = Set(self.assetIDs)
        recorded = decisions.filter { visible.contains($0.key) }
    }

    func decisions(in ids: Set<String>) -> [String: Decision] {
        recorded.filter { ids.contains($0.key) }
    }

    public var decisions: [String: Decision] {
        let visible = Set(assetIDs)
        return recorded.filter { visible.contains($0.key) }
    }

    public var currentAssetID: String? { assetIDs.first { recorded[$0] == nil } }
    public var queuedAssetIDs: [String] { assetIDs.filter { recorded[$0] == .queuedForDeletion } }
    var canUndo: Bool {
        let visible = Set(assetIDs)
        return history.contains { visible.contains($0) && recorded[$0] != nil }
    }

    // Start another pass over previously kept, currently accessible items only.
    // Existing deletion marks and decisions outside this scope remain intact.
    @discardableResult
    mutating func restartKept(in ids: Set<String>) -> Bool {
        let scope = Set(assetIDs).intersection(ids)
        let kept = scope.filter { recorded[$0] == .keep }
        guard !kept.isEmpty else { return false }
        for id in kept { recorded.removeValue(forKey: id) }
        history.removeAll { scope.contains($0) }
        return true
    }

    // Only callers iterating current, authorized library records may use this.
    func isMarkedForDeletion(_ id: String) -> Bool { recorded[id] == .queuedForDeletion }

    // Unavailable assets retain their local decisions, but never enter a visible review set.
    public mutating func reconcile(assetIDs: [String]) {
        guard self.assetIDs != assetIDs else { return }
        var seen = Set<String>()
        self.assetIDs = assetIDs.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    @discardableResult
    public mutating func decide(_ decision: Decision, for assetID: String) -> Bool {
        guard currentAssetID == assetID else { return false }
        recorded[assetID] = decision
        history.append(assetID)
        return true
    }

    @discardableResult
    public mutating func decideAvailable(_ decision: Decision, for assetID: String) -> Bool {
        guard assetIDs.contains(assetID), recorded[assetID] == nil else { return false }
        recorded[assetID] = decision
        history.append(assetID)
        return true
    }

    public mutating func unmark(_ id: String) {
        guard assetIDs.contains(id), recorded[id] == .queuedForDeletion else { return }
        recorded.removeValue(forKey: id)
        history.removeAll { $0 == id }
    }

    @discardableResult
    public mutating func undo() -> String? {
        let visible = Set(assetIDs)
        guard let index = history.lastIndex(where: { visible.contains($0) && recorded[$0] != nil }) else { return nil }
        let id = history.remove(at: index)
        recorded.removeValue(forKey: id)
        return id
    }

    mutating func undoDecision(for id: String) -> Bool {
        guard assetIDs.contains(id), recorded.removeValue(forKey: id) != nil else { return false }
        history.removeAll { $0 == id }
        return true
    }

    public mutating func confirmDeleted(_ ids: Set<String>) {
        assetIDs.removeAll { ids.contains($0) }
        for id in ids { recorded.removeValue(forKey: id) }
        history.removeAll { ids.contains($0) }
    }
}
