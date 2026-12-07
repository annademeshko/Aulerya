import Foundation
import Testing
@testable import TidyFeature

struct ProgressRecoveryTests {
    @Test @MainActor func malformedHistoryRequiresExplicitRecoveryAndPreservesOriginal() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = ProgressStore(url: directory.appendingPathComponent("progress.json"))
        let malformed = Data("{invalid".utf8)
        try malformed.write(to: store.url)
        let model = LibraryModel(fixture: true, storeOverride: store)
        await model.refresh()
        #expect(model.storageError)
        #expect(model.malformedProgress)
        #expect(model.sortingBlocked)
        model.retryProgressStorage()
        #expect(model.storageError)
        #expect(try Data(contentsOf: store.url) == malformed)
        model.recoverMalformedProgress()
        #expect(!model.storageError)
        #expect(!model.sortingBlocked)
        #expect(try store.load() == ProgressSnapshot())
        let backups = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("progress-recovery-") }
        let backup = try #require(backups.first)
        #expect(backups.count == 1)
        #expect(try Data(contentsOf: backup) == malformed)
    }

    @Test @MainActor func unsupportedSchemaCannotBeResetThroughRecovery() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = ProgressStore(url: directory.appendingPathComponent("progress.json"))
        let original = Data("{\"version\":2}".utf8)
        try original.write(to: store.url)
        let model = LibraryModel(fixture: true, storeOverride: store)
        await model.refresh()
        #expect(model.storageError)
        #expect(!model.malformedProgress)
        model.recoverMalformedProgress()
        #expect(model.storageError)
        #expect(try Data(contentsOf: store.url) == original)
    }

    @Test @MainActor func retryAfterWriteFailureKeepsLastDurableDecisions() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("not a directory".utf8).write(to: directory)
        let store = ProgressStore(url: directory.appendingPathComponent("progress.json"))
        let model = LibraryModel(fixture: true, storeOverride: store)
        await model.refresh()
        let month = try #require(model.months.first)
        let id = try #require(month.photos.first?.id)
        #expect(!(await model.commitSwipe(.queuedForDeletion, id: id, month: month)))
        #expect(model.storageError)
        try FileManager.default.removeItem(at: directory)
        model.retryProgressStorage()
        #expect(!model.storageError)
        #expect(model.reviewRecords(.mixed).isEmpty)
        #expect(await model.commitSwipe(.keep, id: id, month: month))
        #expect(try store.load().sessions[month.id]?.decisions[id] == .keep)
    }
}
