import Testing
import SwiftUI
import UIKit
import CoreText
@testable import TidyFeature

struct SortingSessionTests {
    @Test func deduplicatesAssetsInOriginalOrder() {
        let session = SortingSession(assetIDs: ["a", "b", "a", "", "c"])
        #expect(session.assetIDs == ["a", "b", "c"])
        #expect(session.currentAssetID == "a")
    }

    @Test func decisionsOnlyMarkAssetsLocally() {
        var session = SortingSession(assetIDs: ["a", "b"])
        let accepted1 = session.decide(.queuedForDeletion, for: "a")
        #expect(accepted1)
        #expect(session.currentAssetID == "b")
        let accepted2 = session.decide(.keep, for: "b")
        #expect(accepted2)
        #expect(session.currentAssetID == nil)
        #expect(session.queuedAssetIDs == ["a"])
    }

    @Test func duplicateOrStaleDecisionDoesNotAdvanceSession() {
        var session = SortingSession(assetIDs: ["a", "b"])
        let accepted3 = session.decide(.keep, for: "a")
        #expect(accepted3)
        let accepted4 = session.decide(.queuedForDeletion, for: "a")
        #expect(!accepted4)
        let accepted5 = session.decide(.queuedForDeletion, for: "unknown")
        #expect(!accepted5)
        #expect(session.currentAssetID == "b")
        #expect(session.queuedAssetIDs.isEmpty)
    }

    @Test func undoRestoresPreviousAssetAndRemovesQueuedMark() {
        var session = SortingSession(assetIDs: ["a"])
        let accepted6 = session.decide(.queuedForDeletion, for: "a")
        #expect(accepted6)
        #expect(session.undo() == "a")
        #expect(session.currentAssetID == "a")
        #expect(session.queuedAssetIDs.isEmpty)
        #expect(session.undo() == nil)
    }

    @Test func restartOnlyClearsKeptItemsInVisibleScope() {
        var session = SortingSession(assetIDs: ["kept", "marked", "outside", "hidden"])
        let result1 = session.decide(.keep, for: "kept")
        #expect(result1)
        let result2 = session.decide(.queuedForDeletion, for: "marked")
        #expect(result2)
        let result3 = session.decide(.keep, for: "outside")
        #expect(result3)
        let result4 = session.decide(.keep, for: "hidden")
        #expect(result4)
        session.reconcile(assetIDs: ["kept", "marked", "outside"])
        let result5 = session.restartKept(in: ["kept", "marked", "hidden"])
        #expect(result5)
        #expect(session.currentAssetID == "kept")
        #expect(session.queuedAssetIDs == ["marked"])
        #expect(session.decisions["outside"] == .keep)
        let result6 = session.restartKept(in: ["kept", "marked"])
        #expect(!result6)
        session.reconcile(assetIDs: ["kept", "marked", "outside", "hidden"])
        #expect(session.decisions["hidden"] == .keep)
        let result7 = session.decide(.keep, for: "kept")
        #expect(result7)
        let undone = session.undo()
        #expect(undone == "kept")
        #expect(session.queuedAssetIDs == ["marked"])
    }

    @Test func emptyLibraryCannotBeSorted() {
        var session = SortingSession(assetIDs: [])
        #expect(session.currentAssetID == nil)
        let accepted7 = session.decide(.keep, for: "a")
        #expect(!accepted7)
        #expect(session.undo() == nil)
    }
}

import Foundation
import Photos

struct PhotoMonthTests {
    @Test func groupsByCalendarMonthAndKeepsUndatedAssets() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let dec = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        let nov = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30)))
        let records = [PhotoRecord(id: "a", date: dec), PhotoRecord(id: "b", date: nov), PhotoRecord(id: "c", date: nil), PhotoRecord(id: "a", date: dec)]
        let months = PhotoMonth.group(records, calendar: calendar)
        #expect(months.count == 3)
        #expect(months[0].photos.map(\.id) == ["a"])
        #expect(months[1].photos.map(\.id) == ["b"])
        #expect(months[2].date == nil)
    }

    @Test func removingMarkReturnsPhotoToUnsorted() {
        var session = SortingSession(assetIDs: ["a", "b"])
        let accepted = session.decide(.queuedForDeletion, for: "a")
        #expect(accepted)
        session.unmark("a")
        #expect(session.queuedAssetIDs.isEmpty)
        #expect(session.currentAssetID == "a")
        let undone = session.undo()
        #expect(undone == nil)
    }

    @Test func photoAccessMappingDoesNotTreatLimitedAsFull() {
        #expect(PhotoAccess(.limited) == .limited)
        #expect(PhotoAccess(.authorized).canRead)
        #expect(PhotoAccess(.limited).canRead)
        #expect(!PhotoAccess(.denied).canRead)
        #expect(!PhotoAccess(.restricted).canRead)
        #expect(!PhotoAccess(.notDetermined).canRead)
    }
}

struct ProgressSafetyTests {
    @Test func lostAccessDoesNotEraseDecisionOrCountAsDeletion() {
        var session = SortingSession(assetIDs: ["a", "b"])
        let accepted = session.decide(.queuedForDeletion, for: "a")
        #expect(accepted)
        session.reconcile(assetIDs: ["b"])
        #expect(session.queuedAssetIDs.isEmpty)
        #expect(session.decisions.isEmpty)
        let undone = session.undo()
        #expect(undone == nil)
        session.reconcile(assetIDs: ["a", "b"])
        #expect(session.queuedAssetIDs == ["a"])
    }

    @Test func confirmedDeletionIsIdempotentAndDoesNotTouchOtherAssets() {
        var session = SortingSession(assetIDs: ["a", "b", "c"])
        _ = session.decide(.queuedForDeletion, for: "a")
        _ = session.decide(.keep, for: "b")
        let operation = PendingDeletion(monthID: "m", assetIDs: ["a"])
        var snapshot = ProgressSnapshot(sessions: ["m": session], pending: operation)
        snapshot.finishConfirmed(operation)
        snapshot.finishConfirmed(operation)
        #expect(snapshot.confirmedDeleted == 1)
        #expect(snapshot.pending == nil)
        #expect(snapshot.sessions["m"]?.assetIDs == ["b", "c"])
        #expect(snapshot.sessions["m"]?.decisions == ["b": .keep])
    }

    @Test func journalRoundTripAndUnconfirmedOperationArePreserved() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProgressStore(url: directory.appendingPathComponent("progress.json"))
        var state = SortingSession(assetIDs: ["a", "b"])
        _ = state.decide(.queuedForDeletion, for: "a")
        let pending = PendingDeletion(monthID: "m", assetIDs: ["a"])
        let snapshot = ProgressSnapshot(sessions: ["m": state], pending: pending)
        try store.save(snapshot)
        let restored = try store.load()
        #expect(restored == snapshot)
        #expect(restored.confirmedDeleted == 0)
        #expect(restored.sessions["m"]?.queuedAssetIDs == ["a"])
    }
}

struct MediaMatchingTests {
    @Test func exactRequiresSameDigestAndDimensions() {
        let a = PhotoRecord(id: "a", date: nil, width: 100, height: 100)
        let b = PhotoRecord(id: "b", date: nil, width: 100, height: 100)
        let c = PhotoRecord(id: "c", date: nil, width: 200, height: 100)
        let d = PhotoRecord(id: "d", date: nil, width: 100, height: 100)
        let groups = DuplicateMatching.exactGroups([a,b,c,d], digests: ["a":"same","b":"same","c":"same","d":"different"])
        #expect(groups.count == 1)
        #expect(Set(groups.first?.photos.map(\.id) ?? []) == ["a","b"])
    }

    @Test func neverSuggestDeletingFavoriteOrEveryCopy() {
        let a = PhotoRecord(id: "a", date: nil, favorite: true)
        let b = PhotoRecord(id: "b", date: nil)
        let group = DuplicateGroup(photos: [a,b], exact: true)
        #expect(group.suggestedSelection == ["b"])
        #expect(group.safeSelection(["a","b","unknown"]) == ["b"])
        #expect(DuplicateGroup(photos: [a,b], exact: false).suggestedSelection.isEmpty)
    }

    @Test func similarRequiresTimeAspectColorAndHash() {
        let now = Date(timeIntervalSince1970: 1000)
        let a = PhotoRecord(id: "a", date: now, width: 100, height: 100)
        let b = PhotoRecord(id: "b", date: now.addingTimeInterval(30), width: 100, height: 100)
        let c = PhotoRecord(id: "c", date: now.addingTimeInterval(300), width: 100, height: 100)
        let d = PhotoRecord(id: "d", date: now.addingTimeInterval(40), width: 100, height: 100)
        let f = VisualFingerprint(bits: 0b10101, red: 80, green: 80, blue: 80)
        let wrongColor = VisualFingerprint(bits: f.bits, red: 200, green: 80, blue: 80)
        let groups = DuplicateMatching.similarGroups([a,b,c,d], fingerprints: ["a":f,"b":f,"c":f,"d":wrongColor])
        #expect(groups.count == 1)
        #expect(Set(groups.first?.photos.map(\.id) ?? []) == ["a","b"])
        #expect(groups.first?.exact == false)
    }

    @Test func videoSkipDoesNotMakeDecisionOrPreventUndo() {
        var session = SortingSession(assetIDs: ["a","b"])
        let accepted = session.decideAvailable(.queuedForDeletion, for: "b")
        #expect(accepted)
        #expect(session.currentAssetID == "a")
        #expect(session.queuedAssetIDs == ["b"])
        #expect(session.undo() == "b")
        #expect(session.decisions.isEmpty)
    }

    @Test func confirmedDeletionClearsAllOverlappingSessions() {
        var a = SortingSession(assetIDs: ["p","other"])
        _ = a.decide(.queuedForDeletion, for: "p")
        var b = SortingSession(assetIDs: ["p","v"])
        _ = b.decide(.queuedForDeletion, for: "p")
        let operation = PendingDeletion(monthID: "mixed", assetIDs: ["p"])
        var snapshot = ProgressSnapshot(sessions: ["month": a, "videos": b], pending: operation, duplicateChoices: ["group": ["p"]])
        snapshot.finishConfirmed(operation)
        #expect(snapshot.confirmedDeleted == 1)
        #expect(snapshot.sessions["month"]?.queuedAssetIDs.isEmpty == true)
        #expect(snapshot.sessions["videos"]?.queuedAssetIDs.isEmpty == true)
        #expect(snapshot.duplicateChoices?["group"]?.isEmpty == true)
    }
}


struct CrossDateMatchingTests {
    @Test func exactGroupRepresentativeCanFindOtherEncodings() {
        let a = PhotoRecord(id: "a", date: nil, favorite: true)
        let b = PhotoRecord(id: "b", date: nil)
        let c = PhotoRecord(id: "c", date: nil)
        let group = DuplicateGroup(photos: [a,b], exact: true)
        let candidates = DuplicateMatching.similarCandidates([a,b,c], exact: [group])
        #expect(Set(candidates.map(\.id)) == ["a","c"])
    }

    @Test func findsReencodedCopiesAcrossDatesAndUndatedImports() {
        let now = Date(timeIntervalSince1970: 1000)
        let a = PhotoRecord(id: "a", date: now, width: 4000, height: 3000)
        let b = PhotoRecord(id: "b", date: now.addingTimeInterval(30*86400), width: 1200, height: 900)
        let c = PhotoRecord(id: "c", date: nil, width: 800, height: 600)
        let d = PhotoRecord(id: "d", date: now, width: 4000, height: 3000)
        let f = VisualFingerprint(bits: 0x12345678, red: 80, green: 90, blue: 100, samples: Array(repeating: 90, count: 768))
        let similar = VisualFingerprint(bits: 0x12345679, red: 82, green: 89, blue: 99, samples: Array(repeating: 94, count: 768))
        let different = VisualFingerprint(bits: f.bits, red: 80, green: 90, blue: 100, samples: Array(repeating: 140, count: 768))
        let groups = DuplicateMatching.similarGroups([a,b,c,d], fingerprints: ["a":f,"b":similar,"c":f,"d":different])
        #expect(groups.count == 1)
        #expect(Set(groups.first?.photos.map(\.id) ?? []) == ["a","b","c"])
        #expect(groups.first?.suggestedSelection.isEmpty == true)
    }
}


struct SwipeReleaseTests {
    @Test func commitsHorizontalDragsAndFastFlicks() {
        #expect(SwipeRelease.decision(horizontal: 100, vertical: 15, predicted: 120, width: 333) == .keep)
        #expect(SwipeRelease.decision(horizontal: -100, vertical: 15, predicted: -120, width: 333) == .queuedForDeletion)
        #expect(SwipeRelease.decision(horizontal: 45, vertical: 10, predicted: 200, width: 333) == .keep)
        #expect(SwipeRelease.decision(horizontal: -45, vertical: 10, predicted: -200, width: 333) == .queuedForDeletion)
    }

    @Test func cancelsShortVerticalAndReversedGestures() {
        #expect(SwipeRelease.decision(horizontal: 20, vertical: 5, predicted: 250, width: 333) == nil)
        #expect(SwipeRelease.decision(horizontal: 55, vertical: 150, predicted: 250, width: 333) == nil)
        #expect(SwipeRelease.decision(horizontal: 45, vertical: 10, predicted: -200, width: 333) == nil)
        #expect(SwipeRelease.decision(horizontal: 45, vertical: 10, predicted: 60, width: 333) == nil)
    }

    @Test func periodProjectionPreservesOrderAndUndatedRecords() throws {
        let calendar = Calendar(identifier: .gregorian)
        let a = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        let b = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        let c = try #require(calendar.date(from: DateComponents(year: 2025, month: 12, day: 1)))
        let months = PhotoMonth.group([PhotoRecord(id: "a", date: a), PhotoRecord(id: "b", date: b), PhotoRecord(id: "c", date: c), PhotoRecord(id: "u", date: nil)], calendar: calendar)
        #expect(LibraryPeriod.all.filter(months) == months)
        #expect(LibraryPeriod.year(months[0].year).filter(months).map(\.id) == [months[0].id, months[1].id])
        #expect(LibraryPeriod.month(months[1].id).filter(months) == [months[1]])
        #expect(LibraryPeriod.year(months[3].year).filter(months) == [months[3]])
        #expect(LibraryPeriod.month("missing").filter(months).isEmpty)
    }
}


struct LibraryCollectionTests {
    @Test func sizesDeduplicateAndDoNotInventMissingBytes() {
        let summary = MediaSizeSummary.summarize(["a", "a", "b", "c"], sizes: ["a": 1000, "b": 2000])
        #expect(summary.bytes == 3000)
        #expect(summary.known == 2)
        #expect(summary.total == 3)
        #expect(summary.text.hasPrefix("≥"))
        #expect(MediaSizeSummary.summarize(["missing"], sizes: [:]).text == "Size unavailable")
    }

    @Test @MainActor func collectionDecisionsAndReviewShareCanonicalJournal() async throws {
        let model = LibraryModel(fixture: true)
        await model.refresh()
        let month = try #require(model.months.first)
        let a = month.photos[0].id, b = month.photos[1].id
        model.decideInCollection(.queuedForDeletion, id: b)
        #expect(model.session(for: month).queuedAssetIDs == [b])
        model.decideInCollection(.keep, id: a)
        #expect(model.collectionDecisions([a,b]).count == 2)
        #expect(model.reviewRecords(.collection([a])).isEmpty)
        #expect(model.reviewRecords(.collection([b])).map(\.id) == [b])
        model.undoInCollection([a])
        #expect(model.session(for: month).currentAssetID == a)
        model.removeFromReview(b, scope: .collection([b]))
        #expect(model.session(for: month).queuedAssetIDs.isEmpty)
    }

    @Test func oldSnapshotLoadsWithoutSizeHistory() throws {
        let raw = Data(#"{"version":1,"sessions":{},"confirmedDeleted":7}"#.utf8)
        let old = try JSONDecoder().decode(ProgressSnapshot.self, from: raw)
        #expect(old.confirmedDeleted == 7)
        #expect(old.measuredDeletedBytes == nil)
        #expect(old.measuredDeletedCount == nil)
    }
}


struct UnifiedMatchTests {
    @Test func overlappingGroupsAlwaysRetainOneMember() {
        let a = PhotoRecord(id: "a", date: nil, favorite: true)
        let b = PhotoRecord(id: "b", date: nil)
        let c = PhotoRecord(id: "c", date: nil)
        let groups = [DuplicateGroup(photos: [a,b], exact: true),
                      DuplicateGroup(photos: [a,c], exact: false)]
        let selected = DuplicateMatching.protectGroupKeepers(["a","b","c"], groups: groups)
        #expect(selected == ["b","c"])
        #expect(groups.allSatisfy { !Set($0.photos.map(\.id)).isSubset(of: selected) })
    }

    @Test @MainActor func unifiedReviewPreservesSelectionsAndRemovesMarks() async throws {
        let model = LibraryModel(fixture: true)
        await model.refresh()
        model.startScan()
        let exact = try #require(model.matchGroups.first(where: { $0.exact }))
        let similar = try #require(model.matchGroups.first(where: { !$0.exact }))
        let id = try #require(similar.photos.first?.id)
        #expect(model.reviewRecords(.matches).count == 1)
        model.applyMatchSelection([id], to: similar)
        #expect(model.reviewRecords(.matches).count == 2)
        model.removeFromReview(id, scope: .matches)
        #expect(model.reviewRecords(.matches).count == 1)
        #expect(model.matchSelection(for: exact).count == 1)
        #expect(model.matchSelection(for: similar).isEmpty)
    }
}

struct InteractiveSwipeReliabilityTests {
    @Test func largeCollectionProjectionFiltersWithoutReplayingDecisions() {
        let ids = (0..<20_000).map { "asset-\($0)" }
        var decisions = Dictionary(uniqueKeysWithValues: ids.prefix(18_000).map { ($0, SortingSession.Decision.keep) })
        decisions["asset-2"] = .queuedForDeletion
        decisions["not-visible"] = .queuedForDeletion
        let state = SortingSession(assetIDs: ids, decisions: decisions)
        #expect(state.decisions.count == 18_000)
        #expect(state.currentAssetID == "asset-18000")
        #expect(state.queuedAssetIDs == ["asset-2"])
    }

    @Test @MainActor func asyncSwipeIsDurableAndRejectsDuplicate() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProgressStore(url: directory.appendingPathComponent("progress.json"))
        let model = LibraryModel(fixture: true, storeOverride: store)
        await model.refresh()
        let month = try #require(model.months.first)
        let id = try #require(month.photos.first?.id)
        async let first = model.commitSwipe(.keep, id: id, month: month)
        async let second = model.commitSwipe(.queuedForDeletion, id: id, month: month)
        let results = await [first, second]
        #expect(results.filter { $0 }.count == 1)
        #expect(model.session(for: month).decisions.count == 1)
        let saved = try store.load()
        #expect(saved.sessions[month.id]?.decisions == model.session(for: month).decisions)
        let restored = LibraryModel(fixture: true, storeOverride: store)
        await restored.refresh()
        #expect(restored.session(for: month).decisions == model.session(for: month).decisions)
    }

    @Test @MainActor func repeatPassIsDurableAndPreservesQueueAndOtherPeriods() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProgressStore(url: directory.appendingPathComponent("progress.json"))
        try store.save(ProgressSnapshot(confirmedDeleted: 7, measuredDeletedBytes: 1234))
        let model = LibraryModel(fixture: true, storeOverride: store)
        await model.refresh()
        let month = try #require(model.months.first)
        let other = try #require(model.months.dropFirst().first)
        let a = try #require(month.photos.first?.id)
        let b = try #require(month.photos.dropFirst().first?.id)
        let c = try #require(other.photos.first?.id)
        let video = try #require(model.videos.first?.id)
        #expect(await model.commitSwipe(.queuedForDeletion, id: a, month: month))
        #expect(await model.commitSwipe(.keep, id: b, month: month))
        #expect(await model.commitSwipe(.keep, id: c, month: other))
        #expect(await model.commitSwipe(.keep, id: video, video: true))
        #expect(await model.restartSorting(ids: Set([a, b, video])))
        #expect(model.session(for: month).currentAssetID == b)
        #expect(model.reviewRecords(.mixed).map(\.id) == [a])
        #expect(!model.session(for: month).canUndo)
        #expect(model.session(for: other).decisions[c] == .keep)
        #expect(model.videoSession.currentAssetID == video)
        #expect(!(await model.restartSorting(ids: Set([a, b, video]))))
        let saved = try store.load()
        #expect(saved.confirmedDeleted == 7)
        #expect(saved.measuredDeletedBytes == 1234)
        let restored = LibraryModel(fixture: true, storeOverride: store)
        await restored.refresh()
        #expect(restored.reviewRecords(.mixed).map(\.id) == [a])
        #expect(restored.session(for: month).currentAssetID == b)
        #expect(restored.session(for: other).decisions[c] == .keep)
        #expect(restored.videoSession.currentAssetID == video)
    }

    @Test @MainActor func failedSwipeWriteDoesNotAdvanceOrAllowDeletion() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("not a directory".utf8).write(to: directory)
        let model = LibraryModel(fixture: true, storeOverride: ProgressStore(url: directory.appendingPathComponent("progress.json")))
        await model.refresh()
        let month = try #require(model.months.first)
        let id = try #require(month.photos.first?.id)
        #expect(!(await model.commitSwipe(.queuedForDeletion, id: id, month: month)))
        #expect(model.session(for: month).currentAssetID == id)
        #expect(model.storageError)
        #expect(model.sortingBlocked)
        #expect(model.reviewRecords(.month(month.id)).isEmpty)
    }
}

struct DesignQualityTests {
    @Test @MainActor func sharedMediaPaletteAndProgressOpacity() {
        let traits = UITraitCollection(userInterfaceStyle: .light)
        func components(_ color: Color) -> [CGFloat] {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(color).resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
            return [r,g,b,a]
        }
        #expect(components(TidyTheme.storagePhotos) == components(TidyTheme.categoryFront(TidyTheme.photosSurfaceHex)))
        #expect(components(TidyTheme.storageVideos) == components(TidyTheme.categoryFront(TidyTheme.videosSurfaceHex)))
        #expect(TidyTheme.progressTrackOpacity == 0.20)
        let track = components(TidyTheme.progressTrack)
        let fill = components(TidyTheme.progressFill)
        #expect(zip(track.prefix(3), fill.prefix(3)).allSatisfy { abs($0 - $1) < 0.001 })
        #expect(abs(track[3] - 0.2) < 0.001)
    }

    @Test @MainActor func bundledFontInstancesResolve() throws {
        TidyFonts.register()
        for (family, weight) in [("Archivo", 800), ("Gabarito", 400), ("Gabarito", 500), ("Gabarito", 600), ("Gabarito", 700), ("Gabarito", 800)] {
            let name = TidyFonts.postScriptName(family: family, weight: weight)
            let font = try #require(UIFont(name: name, size: 17), "Missing named font instance: \(name)")
            #expect(font.fontName == name)
        }
    }

    @Test @MainActor func increasedContrastImprovesSecondaryText() {
        func luminance(_ color: Color, _ style: UIUserInterfaceStyle, _ contrast: UIAccessibilityContrast) -> Double {
            let traits = UITraitCollection(traitsFrom: [
                UITraitCollection(userInterfaceStyle: style),
                UITraitCollection(accessibilityContrast: contrast)
            ])
            let resolved = UIColor(color).resolvedColor(with: traits)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
            func linear(_ v: CGFloat) -> Double {
                let x = Double(v)
                return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        func ratio(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
        for style in [UIUserInterfaceStyle.light, .dark] {
            let surface = luminance(TidyTheme.canvas, style, .normal)
            let standard = ratio(luminance(TidyTheme.muted, style, .normal), surface)
            let increased = ratio(luminance(TidyTheme.muted, style, .high), surface)
            #expect(standard >= 4.5)
            #expect(increased > standard)
            #expect(increased >= 7)
        }
    }
}

struct LibrarySizeCacheTests {
    @Test func validatedCacheSurvivesRestartAndRejectsChangedOrHiddenAssets() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = LibrarySizeCache(url: directory.appendingPathComponent("sizes.json"))
        let now = Date(timeIntervalSinceReferenceDate: 1000)
        let unchanged = PhotoRecord(id: "a", date: nil, width: 100, height: 100, modified: now)
        let changed = PhotoRecord(id: "b", date: nil, width: 100, height: 100, modified: now)
        let hidden = PhotoRecord(id: "c", date: nil, width: 100, height: 100, modified: now)
        let unknown = PhotoRecord(id: "d", date: nil, width: 100, height: 100)
        let records = ["a": unchanged, "b": changed, "c": hidden, "d": unknown]
        let entries = LibrarySizeCache.entries(sizes: ["a": 100, "b": 200, "c": 300, "d": 400], records: records)
        #expect(entries.count == 3)
        cache.save(entries)
        let reopened = LibrarySizeCache(url: cache.url)
        let fresh = ["a": unchanged, "b": PhotoRecord(id: "b", date: nil, width: 100, height: 100, modified: now.addingTimeInterval(1)), "d": unknown]
        #expect(LibrarySizeCache.validated(reopened.load(), records: fresh) == ["a": 100])
        #expect(LibrarySizeCache.validated(reopened.load(), records: [:]).isEmpty)
    }

    @Test func corruptedCacheIsDisposableAndOlderWriterCannotRestoreRemovedEntries() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = LibrarySizeCache(url: directory.appendingPathComponent("sizes.json"))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("invalid".utf8).write(to: cache.url)
        #expect(cache.load().isEmpty)
        let record = PhotoRecord(id: "a", date: nil, modified: Date())
        let entry = try #require(MeasuredAssetSize(record: record, bytes: 42))
        let writer = LibrarySizeCacheWriter()
        await writer.persist(["a": entry], revision: 1, to: cache)
        #expect(cache.load().count == 1)
        await writer.persist([:], revision: 3, to: cache)
        await writer.persist(["a": entry], revision: 2, to: cache)
        #expect(cache.load().isEmpty)
    }
}

struct StorageComparisonTests {
    @Test func fractionsReflectOnlyDisplayedValues() throws {
        let values = try #require(StorageComparison(photos: 195, videos: 105, available: 200).fractions)
        #expect(values == [0.39, 0.21, 0.4])
        #expect(StorageComparison(photos: 0, videos: 0, available: 100).fractions == [0, 0, 1])
        #expect(StorageComparison(photos: 100, videos: 0, available: 0).fractions == [1, 0, 0])
        #expect(StorageComparison(photos: 0, videos: 0, available: 0).fractions == nil)
        #expect(StorageComparison(photos: 100, videos: 50, available: nil).fractions == nil)
        #expect(StorageComparison(photos: 100, videos: 50, available: -1).fractions == nil)
    }
}

struct TutorialAchievementMotionTests {
    @Test func revealEndsAtRestAndStaggersStickerAndResult() {
        let start = TutorialAchievementMotion(elapsed: 0)
        #expect(start.cardOpacity == 0)
        #expect(start.stickerOpacity == 0)
        #expect(start.resultOpacity == 0)
        let early = TutorialAchievementMotion(elapsed: 0.10)
        #expect(early.cardOpacity > early.stickerOpacity)
        #expect(early.resultOpacity == 0)
        let peak = TutorialAchievementMotion(elapsed: 0.28)
        #expect(peak.stickerScale > 1)
        let end = TutorialAchievementMotion(elapsed: TutorialAchievementMotion.duration)
        #expect(end.cardOpacity == 1)
        #expect(end.stickerOpacity == 1)
        #expect(abs(end.stickerScale - 1) < 0.0001)
        #expect(end.stickerRotation == 0)
        #expect(end.resultOpacity == 1)
        #expect(end.cardOffset == 0 && end.stickerOffset == 0 && end.resultOffset == 0)
    }
}

struct DeletionAchievementCopyTests {
    @Test func receiptUsesOneCountPerMediaType() {
        #expect(DeletionAchievementCopy.summary(photos: 72, videos: 0) == "72 photos deleted")
        #expect(DeletionAchievementCopy.summary(photos: 1, videos: 0) == "1 photo deleted")
        #expect(DeletionAchievementCopy.summary(photos: 0, videos: 1) == "1 video deleted")
        #expect(DeletionAchievementCopy.summary(photos: 0, videos: 12) == "12 videos deleted")
        #expect(DeletionAchievementCopy.summary(photos: 1, videos: 2) == "1 photo and 2 videos deleted")
        #expect(DeletionAchievementCopy.summary(photos: 3, videos: 1) == "3 photos and 1 video deleted")
    }
}

struct BrandIntroMotionTests {
    @Test func lettersEnterInOrderAndDotArrivesAfterLettersSettle() {
        let start = BrandIntroMotion(elapsed: 0)
        let first = BrandIntroMotion(elapsed: 0.04)
        let middle = BrandIntroMotion(elapsed: 0.31)
        let lettersSettled = BrandIntroMotion(elapsed: 1.29)
        #expect(start.progress(for: 0) == 0)
        #expect(first.progress(for: 0) > 0)
        #expect(first.progress(for: 1) == 0)
        #expect(middle.progress(for: 0) > middle.progress(for: 1))
        #expect(middle.progress(for: 5) == 0)
        for index in 0..<BrandIntroMotion.letterCount {
            #expect(abs(lettersSettled.progress(for: index) - 1) < 0.0001)
        }
        #expect(lettersSettled.progress(for: 7) == 0)
        #expect(BrandIntroMotion(elapsed: 1.42).progress(for: 7) > 0)
    }

    @Test func glyphsLandWithoutDriftAndDotPopSettles() {
        let peak = BrandIntroMotion(elapsed: BrandIntroMotion.dotStart + BrandIntroMotion.dotDuration * 0.72)
        let end = BrandIntroMotion(elapsed: BrandIntroMotion.duration)
        #expect(peak.dotScale > 1.1)
        #expect(abs(end.dotScale - 1) < 0.0001)
        #expect(abs(end.dotLift) < 0.0001)
        for index in 0...BrandIntroMotion.letterCount {
            #expect(end.remainingTravel(for: index) == 0)
        }
    }
}
