import Foundation
import Observation

enum ReviewScope: Hashable {
    case month(String), mixed, exact, similar, matches, collection(Set<String>)
}

struct MediaDeletionReceipt: Identifiable {
    let id = UUID()
    let photos: Int
    let videos: Int
    var total: Int { photos + videos }
}

enum ScanPhase { case idle, scanning, ready, interrupted }

@MainActor @Observable
final class LibraryModel {
    let service = PhotoLibrary()
    private(set) var access: PhotoAccess = .notDetermined
    private(set) var months: [PhotoMonth] = []
    private(set) var videos: [PhotoRecord] = []
    private(set) var metadata = LibraryMetadata()
    private(set) var metadataLoading = false
    @ObservationIgnored private var metadataTask: Task<Void, Never>?
    private var metadataGeneration = 0
    private(set) var metadataChecked = 0
    @ObservationIgnored private var measuredRecords: [String: PhotoRecord] = [:]
    @ObservationIgnored private var attemptedSizes = Set<String>()
    @ObservationIgnored private var albumsLoaded = false
    @ObservationIgnored private var albumsReloadPending = false
    @ObservationIgnored private var refreshInFlight = false
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private var refreshAlbumsRequested = false
    @ObservationIgnored private var cacheLoaded = false
    @ObservationIgnored private var cachedSizeEntries: [String: MeasuredAssetSize] = [:]
    @ObservationIgnored private let sizeCache = LibrarySizeCache.standard()
    @ObservationIgnored private let sizeCacheWriter = LibrarySizeCacheWriter()
    @ObservationIgnored private var cacheRevision = 0
    @ObservationIgnored private var lastCacheCount = 0
    @ObservationIgnored private var lastCacheWrite = Date.distantPast
    var metadataTotal: Int { allMedia.count }
    var unknownSizeCount: Int { max(0, metadataTotal - metadata.sizes.count) }
    func retrySizes(network: Bool = false) {
        guard !metadataLoading, access.canRead, !fixture else { return }
        attemptedSizes = Set(metadata.sizes.keys)
        refreshMetadata(network: network)
    }
    var allPhotos: [PhotoRecord] { months.flatMap(\.photos) }
    var allMedia: [PhotoRecord] { allPhotos + videos }
    var confirmedDeleted: Int { snapshot.confirmedDeleted }
    var measuredDeletedBytes: Int64? { snapshot.measuredDeletedBytes }
    var measuredDeletedCount: Int { snapshot.measuredDeletedCount ?? 0 }
    var largeMedia: [PhotoRecord] {
        allMedia.filter { (metadata.sizes[$0.id] ?? 0) >= LibraryMetadata.largeThreshold }
            .sorted { (metadata.sizes[$0.id] ?? 0) > (metadata.sizes[$1.id] ?? 0) }
    }
    func sizeSummary(_ ids: [String]) -> MediaSizeSummary { .summarize(ids, sizes: metadata.sizes) }

    private(set) var scanPhase: ScanPhase = .idle
    private(set) var scanStoppedByUser = false

    func stopScan() {
        guard scanPhase == .scanning else { return }
        invalidateScan()
        scanStoppedByUser = true
    }
    private(set) var scanResult = DuplicateScan()
    private(set) var scanChecked = 0
    private(set) var scanTotal = 0
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    private var scanGeneration = 0
    var receipt: MediaDeletionReceipt?
    private(set) var loading = false
    private(set) var requesting = false
    private var generation = 0
    private var snapshot = ProgressSnapshot()
    private var store: ProgressStore?
    private(set) var storageError = false
    private(set) var malformedProgress = false
    private var progressLoaded = false
    private(set) var savingSwipe = false
    private var sortingActive = false
    private var metadataNeedsResume = false
    var sortingBlocked: Bool { storageError || savingSwipe || deleting || interrupted || !access.canRead }
    private(set) var deleting = false
    var notice: String?
    var interrupted: Bool { snapshot.pending != nil && !deleting }
    let fixture: Bool

    init(fixture: Bool = false, storeOverride: ProgressStore? = nil) {
        self.fixture = fixture
        guard !fixture || storeOverride != nil else { return }
        do {
            let local = try storeOverride ?? ProgressStore.standard()
            store = local
            snapshot = try local.load()
            progressLoaded = true
        } catch {
            storageError = true
            malformedProgress = error is DecodingError
        }
    }

    func retryProgressStorage() {
        guard storageError, !deleting, !savingSwipe else { return }
        do {
            let local = try store ?? ProgressStore.standard()
            store = local
            if progressLoaded {
                // Keep the last durable state, including any pending deletion.
                try local.save(snapshot)
            } else {
                snapshot = try local.load()
                progressLoaded = true
            }
            storageError = false
            malformedProgress = false
            notice = nil
            invalidateScan()
        } catch {
            malformedProgress = !progressLoaded && error is DecodingError
            notice = "Progress is still unavailable. No photos were changed."
        }
    }

    func recoverMalformedProgress() {
        guard storageError, malformedProgress, !progressLoaded, !deleting, !savingSwipe,
              let store else { return }
        do {
            try store.recoverMalformedSnapshot()
            snapshot = ProgressSnapshot()
            progressLoaded = true
            storageError = false
            malformedProgress = false
            notice = nil
            invalidateScan()
        } catch {
            notice = "Recovery could not finish. The original progress file was not discarded."
        }
    }

    @discardableResult
    private func persist(_ next: ProgressSnapshot) -> Bool {
        guard !storageError, !savingSwipe else { return false }
        do {
            if let store { try store.save(next) }
            else if !fixture { throw CocoaError(.fileWriteUnknown) }
            snapshot = next
            return true
        } catch {
            storageError = true
            notice = "Progress could not be saved. Deletion is blocked."
            return false
        }
    }

    // The full durable journal must be written before the next decision is
    // published. Keep disk encoding and atomic file I/O off the UI actor.
    @discardableResult
    private func persistSwipe(_ next: ProgressSnapshot) async -> Bool {
        guard !sortingBlocked else { return false }
        if fixture && store == nil { return persist(next) }
        guard let store else { return false }
        savingSwipe = true
        defer { savingSwipe = false }
        do {
            try await Task.detached(priority: .userInitiated) { try store.save(next) }.value
            snapshot = next
            return true
        } catch {
            storageError = true
            notice = "Progress could not be saved. Deletion is blocked."
            return false
        }
    }

    func setSortingActive(_ active: Bool) {
        guard sortingActive != active else { return }
        sortingActive = active
        if active {
            // Resource-byte measurement can compete with interactive image
            // decoding. Preserve completed measurements and resume on exit.
            if metadataLoading {
                metadataNeedsResume = true
                metadataGeneration += 1
                metadataTask?.cancel()
                metadataTask = nil
                metadataLoading = false
                if albumsReloadPending { albumsLoaded = false; albumsReloadPending = false }
                saveSizeCache(force: true)
            }
        } else if metadataNeedsResume && access.canRead && !fixture {
            metadataNeedsResume = false
            refreshMetadata()
        }
    }

    func acknowledgeInterrupted() {
        guard interrupted, !storageError, !savingSwipe else { return }
        var next = snapshot
        next.pending = nil
        _ = persist(next)
    }

    func currentMonth(_ original: PhotoMonth) -> PhotoMonth {
        months.first { $0.id == original.id } ?? PhotoMonth(date: original.date, photos: [])
    }

    func refresh(libraryChanged: Bool = false) async {
        guard !deleting else { return }
        if refreshInFlight {
            if libraryChanged { refreshAgain = true; refreshAlbumsRequested = true }
            return
        }
        refreshInFlight = true
        var reloadAlbums = libraryChanged
        repeat {
            refreshAgain = false
            reloadAlbums = reloadAlbums || refreshAlbumsRequested
            refreshAlbumsRequested = false
            await refreshOnce(reloadAlbums: reloadAlbums)
            reloadAlbums = false
        } while refreshAgain && !Task.isCancelled && !deleting
        refreshInFlight = false
    }

    private func refreshOnce(reloadAlbums: Bool) async {
        guard !deleting else { return }
        generation += 1
        let ticket = generation
        if fixture {
            access = .authorized
            let cal = Calendar.current
            let dates = [0, -1, -2, -3].compactMap { cal.date(byAdding: .month, value: $0, to: Date()) }
            months = PhotoMonth.group(dates.enumerated().flatMap { index, date in
                (0..<3).map { PhotoRecord(id: "fixture-\(index)-\($0)", date: date) }
            })
            videos = (0..<3).map { PhotoRecord(id: "fixture-video-\($0)", date: dates.first, width: 1920, height: 1080, duration: Double(16 + $0 * 24)) }
            metadata = LibraryMetadata(sizes: Dictionary(uniqueKeysWithValues: allMedia.enumerated().map { ($0.element.id, Int64($0.offset + 1) * 2_500_000) }),
                albums: [MediaAlbum(id: "fixture-favorites", title: "Favorites", assetIDs: Array(allPhotos.prefix(3)).map(\.id)), MediaAlbum(id: "fixture-trip", title: "Weekend trip", assetIDs: Array(allPhotos.dropFirst(3).prefix(3)).map(\.id) + Array(videos.prefix(1)).map(\.id)), MediaAlbum(id: "fixture-empty", title: "Empty album", assetIDs: [], isActuallyEmpty: true)])
            return
        }
        let previousAccess = access
        access = service.access
        guard access.canRead else {
            months = []
            videos = []
            invalidateScan()
            service.clearSwipePreviews()
            clearMetadataAfterAccessLoss()
            loading = false
            return
        }
        loading = true
        async let loadedPhotos = service.months()
        async let loadedVideos = service.videos()
        let (loaded, clips) = await (loadedPhotos, loadedVideos)
        guard ticket == generation, !Task.isCancelled, !deleting else { return }
        access = service.access
        guard access.canRead else {
            months = []; videos = []
            invalidateScan()
            service.clearSwipePreviews()
            clearMetadataAfterAccessLoss()
            loading = false
            return
        }
        let nextMonths = loaded
        let changed = nextMonths != months || clips != videos || previousAccess != access
        if nextMonths != months { invalidateScan(); service.clearSwipePreviews(); months = nextMonths }
        if clips != videos { service.clearSwipePreviews(); videos = clips }
        let records = Dictionary(uniqueKeysWithValues: allMedia.map { ($0.id, $0) })
        if changed {
            metadataGeneration += 1
            metadataTask?.cancel()
            metadataTask = nil
            metadataLoading = false
            albumsLoaded = false
            albumsReloadPending = false
            let ids = Set(records.keys)
            metadata.albums = metadata.albums.map { album in
                MediaAlbum(id: album.id, title: album.title, assetIDs: album.assetIDs.filter { ids.contains($0) }, isActuallyEmpty: false)
            }
        } else if reloadAlbums {
            // Album-only changes must not restart resource streaming.
            if metadataLoading { albumsReloadPending = true }
            else { albumsLoaded = false }
        } else if cacheLoaded && records == measuredRecords {
            loading = false
            let needsWork = !albumsLoaded || attemptedSizes.count < records.count
            if sortingActive { metadataNeedsResume = needsWork }
            else if needsWork && !metadataLoading { refreshMetadata() }
            return
        }
        if !cacheLoaded, let sizeCache {
            let entries = await Task.detached(priority: .utility) { sizeCache.load() }.value
            guard ticket == generation, !Task.isCancelled, !deleting else { return }
            guard service.access.canRead else {
                access = service.access
                months = []; videos = []
                service.clearSwipePreviews()
                clearMetadataAfterAccessLoss()
                loading = false
                return
            }
            cachedSizeEntries = entries
            cacheLoaded = true
        }
        let unchanged = Set(records.keys.filter { records[$0] == measuredRecords[$0] })
        metadata.sizes = metadata.sizes.filter { unchanged.contains($0.key) }
        let validated = LibrarySizeCache.validated(cachedSizeEntries, records: records)
        metadata.sizes.merge(validated) { current, _ in current }
        attemptedSizes = attemptedSizes.intersection(unchanged).union(metadata.sizes.keys)
        measuredRecords = records
        metadataChecked = attemptedSizes.count
        loading = false
        let needsWork = !albumsLoaded || attemptedSizes.count < records.count
        if sortingActive { metadataNeedsResume = needsWork }
        else if needsWork && !metadataLoading { refreshMetadata() }
        if changed { saveSizeCache(force: true) }
    }

    private func clearMetadataAfterAccessLoss() {
        metadataTask?.cancel()
        metadataTask = nil
        metadataGeneration += 1
        metadata = LibraryMetadata()
        measuredRecords = [:]
        attemptedSizes = []
        albumsLoaded = false
        albumsReloadPending = false
        cachedSizeEntries = [:]
        cacheLoaded = true
        metadataChecked = 0
        metadataLoading = false
        metadataNeedsResume = false
        saveSizeCache(force: true)
    }

    private func saveSizeCache(force: Bool = false) {
        guard !fixture, let sizeCache else { return }
        // Coalesce partial checkpoints; always flush on pause and completion.
        guard force || (metadata.sizes.count - lastCacheCount >= 128 && Date().timeIntervalSince(lastCacheWrite) >= 5) else { return }
        let entries = LibrarySizeCache.entries(sizes: metadata.sizes, records: measuredRecords)
        cachedSizeEntries = entries
        lastCacheCount = metadata.sizes.count
        lastCacheWrite = Date()
        cacheRevision += 1
        let revision = cacheRevision
        let writer = sizeCacheWriter
        Task { await writer.persist(entries, revision: revision, to: sizeCache) }
    }

    private func refreshMetadata(network: Bool = false) {
        guard !metadataLoading, !sortingActive, access.canRead else { return }
        let ids = Set(measuredRecords.keys)
        let cached = metadata.sizes
        let attempted = attemptedSizes
        let reloadAlbums = !albumsLoaded
        let albums = metadata.albums
        guard reloadAlbums || !ids.isSubset(of: attempted.union(cached.keys)) else { return }
        metadataGeneration += 1
        let ticket = metadataGeneration
        metadataLoading = true
        metadataTask = Task { [weak self] in
            let result = await LibraryMetadataService.load(allowed: ids, cached: cached, attempted: attempted,
                                                           cachedAlbums: albums, reloadAlbums: reloadAlbums, network: network) { [weak self] partial, checked in
                await self?.receiveMetadata(partial, checked: checked, ticket: ticket)
            }
            guard let self, !Task.isCancelled, self.metadataGeneration == ticket, self.access.canRead, self.service.access.canRead else { return }
            self.metadata = result
            self.metadataLoading = false
            self.metadataTask = nil
            self.albumsLoaded = true
            self.saveSizeCache(force: true)
            if self.albumsReloadPending {
                self.albumsReloadPending = false
                self.albumsLoaded = false
                self.refreshMetadata()
            }
        }
    }

    private func receiveMetadata(_ partial: LibraryMetadata, checked: Set<String>, ticket: Int) {
        guard metadataGeneration == ticket, access.canRead, service.access.canRead, !Task.isCancelled else { return }
        metadata = partial
        attemptedSizes = checked
        metadataChecked = checked.count
        albumsLoaded = true
        saveSizeCache()
    }

    func displaySize(_ ids: [String]) -> String {
        let summary = sizeSummary(ids)
        if summary.known == 0 && summary.total > 0 {
            return metadataLoading ? "Calculating…" : "Not measured"
        }
        return summary.text
    }

    func request() async {
        guard !requesting else { return }
        requesting = true
        _ = await service.requestAccess()
        await refresh()
        requesting = false
    }

    func session(for month: PhotoMonth) -> SortingSession {
        let ids = currentMonth(month).photos.map(\.id)
        var state = snapshot.sessions[month.id] ?? SortingSession(assetIDs: ids)
        state.reconcile(assetIDs: ids)
        return state
    }

    func decide(_ decision: SortingSession.Decision, id: String, in month: PhotoMonth) {
        guard !sortingBlocked else { return }
        var state = session(for: month)
        if state.decide(decision, for: id) {
            var next = snapshot
            next.sessions[month.id] = state
            _ = persist(next)
        }
    }

    @discardableResult
    func commitSwipe(_ decision: SortingSession.Decision, id: String, month: PhotoMonth? = nil, collection: Bool = false, video: Bool = false) async -> Bool {
        guard !sortingBlocked else { return false }
        let key: String
        var state: SortingSession
        if video {
            key = "videos"
            state = videoSession
        } else {
            guard let actual = collection ? months.first(where: { $0.photos.contains(where: { $0.id == id }) }) : month else { return false }
            key = actual.id
            state = session(for: actual)
        }
        let accepted = (collection || video) ? state.decideAvailable(decision, for: id) : state.decide(decision, for: id)
        guard accepted else { return false }
        var next = snapshot
        next.sessions[key] = state
        return await persistSwipe(next)
    }

    func undo(in month: PhotoMonth) {
        guard !sortingBlocked else { return }
        var state = session(for: month)
        guard state.undo() != nil else { return }
        var next = snapshot
        next.sessions[month.id] = state
        _ = persist(next)
    }

    func unmark(_ id: String, in month: PhotoMonth) {
        guard !sortingBlocked else { return }
        var state = session(for: month)
        state.unmark(id)
        var next = snapshot
        next.sessions[month.id] = state
        _ = persist(next)
    }

    var videoSession: SortingSession {
        var state = snapshot.sessions["videos"] ?? SortingSession(assetIDs: videos.map(\.id))
        state.reconcile(assetIDs: videos.map(\.id))
        return state
    }

    func decideVideo(_ decision: SortingSession.Decision, id: String) {
        guard !sortingBlocked else { return }
        var state = videoSession
        if state.decideAvailable(decision, for: id) {
            var next = snapshot
            next.sessions["videos"] = state
            _ = persist(next)
        }
    }

    func undoVideo() {
        guard !sortingBlocked else { return }
        var state = videoSession
        guard state.undo() != nil else { return }
        var next = snapshot
        next.sessions["videos"] = state
        _ = persist(next)
    }

    // A repeat pass changes only kept decisions in the explicitly chosen scope.
    // Reconcile against current access and write the complete journal atomically.
    @discardableResult
    func restartSorting(ids: Set<String>) async -> Bool {
        guard !sortingBlocked, !ids.isEmpty else { return false }
        var next = snapshot
        var changed = false
        for month in months {
            var state = session(for: month)
            if state.restartKept(in: ids) {
                next.sessions[month.id] = state
                changed = true
            }
        }
        var clips = videoSession
        if clips.restartKept(in: ids) {
            next.sessions["videos"] = clips
            changed = true
        }
        guard changed else { return false }
        return await persistSwipe(next)
    }

    // Collection sorting uses the original month/video journal; albums never
    // own an independent deletion queue or duplicate decisions.
    func collectionDecisions(_ ids: Set<String>) -> [String: SortingSession.Decision] {
        var result: [String: SortingSession.Decision] = [:]
        for month in months {
            guard let state = snapshot.sessions[month.id] else { continue }
            let visible = Set(month.photos.lazy.map(\.id).filter { ids.contains($0) })
            if !visible.isEmpty { result.merge(state.decisions(in: visible)) { a, _ in a } }
        }
        if let state = snapshot.sessions["videos"] {
            let visible = Set(videos.lazy.map(\.id).filter { ids.contains($0) })
            result.merge(state.decisions(in: visible)) { a, _ in a }
        }
        return result
    }

    func decideInCollection(_ decision: SortingSession.Decision, id: String) {
        guard !sortingBlocked else { return }
        if videos.contains(where: { $0.id == id }) { decideVideo(decision, id: id); return }
        guard let month = months.first(where: { $0.photos.contains(where: { $0.id == id }) }) else { return }
        var state = session(for: month)
        guard state.decideAvailable(decision, for: id) else { return }
        var next = snapshot
        next.sessions[month.id] = state
        _ = persist(next)
    }

    func undoInCollection(_ ids: Set<String>) {
        guard access.canRead, !deleting, !storageError, !interrupted else { return }
        // Scope-local undo is selected by the collection view's ordered history.
        guard ids.count == 1, let id = ids.first else { return }
        let key = videos.contains(where: { $0.id == id }) ? "videos" : months.first(where: { $0.photos.contains(where: { $0.id == id }) })?.id
        guard let key, var state = snapshot.sessions[key], state.undoDecision(for: id) else { return }
        var next = snapshot
        next.sessions[key] = state
        _ = persist(next)
    }

    func invalidateScan() {
        scanStoppedByUser = false
        scanGeneration += 1
        scanTask?.cancel()
        scanTask = nil
        scanResult = DuplicateScan()
        if scanPhase != .idle { scanPhase = .interrupted }
    }

    func startScan(network: Bool = false) {
        guard scanPhase != .scanning, access.canRead, !deleting else { return }
        scanGeneration += 1
        let ticket = scanGeneration
        scanStoppedByUser = false
        scanPhase = .scanning
        scanResult = DuplicateScan()
        let photos = months.flatMap(\.photos)
        scanChecked = 0
        scanTotal = photos.count
        if fixture {
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--tidy-scan-hold-qa") {
                return
            }
            #endif
            let group = Array(photos.prefix(2))
            let similar = Array(photos.dropFirst(3).prefix(2))
            scanResult = DuplicateScan(exact: group.count == 2 ? [DuplicateGroup(photos: group, exact: true)] : [],
                                       similar: similar.count == 2 ? [DuplicateGroup(photos: similar, exact: false)] : [],
                                       skipped: 0, total: photos.count)
            scanPhase = .ready
            return
        }
        scanTask = Task { [weak self] in
            let result = await DuplicateScanner.scan(photos, network: network) { [weak self] checked, total in
                await self?.updateScanProgress(checked, total: total, ticket: ticket)
            }
            guard let self, !Task.isCancelled, self.scanGeneration == ticket, self.access.canRead else { return }
            self.scanResult = result
            self.scanPhase = .ready
            self.scanTask = nil
        }
    }

    private func updateScanProgress(_ checked: Int, total: Int, ticket: Int) {
        guard scanGeneration == ticket, scanPhase == .scanning, access.canRead else { return }
        scanChecked = checked
        scanTotal = total
    }

    func resetHistory() {
        guard !deleting, !savingSwipe, !interrupted, !storageError else { return }
        _ = persist(ProgressSnapshot())
        invalidateScan()
    }

    func selection(for group: DuplicateGroup) -> Set<String> {
        group.safeSelection(snapshot.duplicateChoices?[group.id] ?? group.suggestedSelection)
    }

    func applySelection(_ ids: Set<String>, to group: DuplicateGroup) {
        guard !deleting, !storageError, scanPhase == .ready,
              (scanResult.exact + scanResult.similar).contains(group) else { return }
        var next = snapshot
        var choices = next.duplicateChoices ?? [:]
        choices[group.id] = group.safeSelection(ids)
        next.duplicateChoices = choices
        _ = persist(next)
    }

    var matchGroups: [DuplicateGroup] { scanResult.exact + scanResult.similar }

    // One visible queue across overlapping exact/perceptual groups. Never
    // permit a selection to remove every member of any matched group.
    var matchSelectionIDs: Set<String> {
        guard scanPhase == .ready else { return [] }
        let proposed = Set(matchGroups.flatMap { selection(for: $0) })
        return DuplicateMatching.protectGroupKeepers(proposed, groups: matchGroups)
    }

    func matchSelection(for group: DuplicateGroup) -> Set<String> {
        matchSelectionIDs.intersection(group.photos.map(\.id))
    }

    @discardableResult
    func applyMatchSelection(_ ids: Set<String>, to group: DuplicateGroup) -> Bool {
        guard access.canRead, !deleting, !storageError, !interrupted, scanPhase == .ready, matchGroups.contains(group) else { return false }
        let updated = matchSelectionIDs.subtracting(group.photos.map(\.id)).union(group.safeSelection(ids))
        return persistMatchSelection(DuplicateMatching.protectGroupKeepers(updated, groups: matchGroups))
    }

    @discardableResult
    private func persistMatchSelection(_ ids: Set<String>) -> Bool {
        var next = snapshot
        var choices = next.duplicateChoices ?? [:]
        for group in matchGroups {
            choices[group.id] = group.safeSelection(ids.intersection(group.photos.map(\.id)))
        }
        next.duplicateChoices = choices
        return persist(next)
    }

    func reviewRecords(_ scope: ReviewScope) -> [PhotoRecord] {
        switch scope {
        case .month(let id):
            guard let month = months.first(where: { $0.id == id }),
                  let state = snapshot.sessions[id] else { return [] }
            return month.photos.filter { state.isMarkedForDeletion($0.id) }
        case .collection(let ids):
            return reviewRecords(.mixed).filter { ids.contains($0.id) }
        case .mixed:
            let photos = months.flatMap { month -> [PhotoRecord] in
                guard let state = snapshot.sessions[month.id] else { return [] }
                return month.photos.filter { state.isMarkedForDeletion($0.id) }
            }
            guard let state = snapshot.sessions["videos"] else { return photos }
            return photos + videos.filter { state.isMarkedForDeletion($0.id) }
        case .matches:
            let ids = matchSelectionIDs
            var seen = Set<String>()
            return matchGroups.flatMap(\.photos).filter { ids.contains($0.id) && seen.insert($0.id).inserted }
        case .exact, .similar:
            guard scanPhase == .ready else { return [] }
            let groups = scope == .exact ? scanResult.exact : scanResult.similar
            return groups.flatMap { group in
                let selected = selection(for: group)
                return group.photos.filter { selected.contains($0.id) }
            }
        }
    }

    func removeFromReview(_ id: String, scope: ReviewScope) {
        guard !deleting, !storageError, !savingSwipe, !interrupted, access.canRead else { return }
        switch scope {
        case .matches:
            guard scanPhase == .ready else { return }
            persistMatchSelection(matchSelectionIDs.subtracting([id]))
        case .exact, .similar:
            let groups = scope == .exact ? scanResult.exact : scanResult.similar
            guard let group = groups.first(where: { $0.photos.contains(where: { $0.id == id }) }) else { return }
            applySelection(selection(for: group).subtracting([id]), to: group)
        case .month(let key):
            guard let month = months.first(where: { $0.id == key }) else { return }
            unmark(id, in: month)
        case .collection(let ids):
            guard ids.contains(id) else { return }
            removeFromReview(id, scope: .mixed)
        case .mixed:
            if videos.contains(where: { $0.id == id }) {
                var state = videoSession
                state.unmark(id)
                var next = snapshot
                next.sessions["videos"] = state
                _ = persist(next)
            } else if let month = months.first(where: { $0.photos.contains(where: { $0.id == id }) }) {
                unmark(id, in: month)
            }
        }
    }

    func deleteReviewed(_ ids: [String], in month: PhotoMonth) async {
        let records = reviewRecords(.month(month.id))
        guard ids == records.map(\.id) else {
            notice = "Selection changed. Review the photos again."
            return
        }
        await deleteReviewed(records, scope: .month(month.id))
    }

    func deleteReviewed(_ records: [PhotoRecord], scope: ReviewScope) async {
        guard !deleting, !savingSwipe, !fixture, !storageError, !interrupted, access.canRead else { return }
        let ids = records.map(\.id)
        guard !ids.isEmpty, Set(ids).count == ids.count, records == reviewRecords(scope) else {
            notice = "Selection changed. Review the items again."
            return
        }
        let protected: [PhotoRecord]
        if scope == .exact || scope == .similar || scope == .matches {
            let groups = scope == .matches ? matchGroups : scope == .exact ? scanResult.exact : scanResult.similar
            let selectedIDs = Set(ids)
            var seen = Set<String>()
            protected = groups.filter { group in group.photos.contains { selectedIDs.contains($0.id) } }
                .flatMap { group in group.photos.filter { !selectedIDs.contains($0.id) } }
                .filter { seen.insert($0.id).inserted }
        } else { protected = [] }
        deleting = true
        generation += 1
        let key: String
        switch scope { case .month(let id): key = id; case .mixed: key = "mixed"; case .exact: key = "duplicates"; case .similar, .matches: key = "similar"; case .collection: key = "collection" }
        let operation = PendingDeletion(monthID: key, assetIDs: ids)
        var next = snapshot
        // Persist the reviewed duplicate choices before the transaction, including default suggestions.
        if scope == .exact || scope == .similar || scope == .matches {
            var choices = next.duplicateChoices ?? [:]
            let unified = scope == .matches ? Set(ids) : []
            for group in matchGroups {
                choices[group.id] = scope == .matches ? unified.intersection(group.photos.map(\.id)) : selection(for: group)
            }
            next.duplicateChoices = choices
        }
        next.pending = operation
        guard persist(next) else { deleting = false; return }
        do {
            try await service.deleteReviewed(ids, expected: records, protected: protected)
            let measured = ids.compactMap { metadata.sizes[$0] }
            next.finishConfirmed(operation)
            if !measured.isEmpty {
                next.measuredDeletedBytes = (next.measuredDeletedBytes ?? 0) + measured.reduce(0, +)
                next.measuredDeletedCount = (next.measuredDeletedCount ?? 0) + measured.count
            }
            if persist(next) {
                let clips = records.filter(\.isVideo).count
                let photos = ids.count - clips
                receipt = MediaDeletionReceipt(photos: photos, videos: clips)
            } else {
                notice = "Photos reported success, but progress could not be saved. Check Photos before retrying."
            }
        } catch {
            next.pending = nil
            if persist(next) {
                notice = "Deletion was not completed. Your selection is saved. Review and try again."
            }
        }
        deleting = false
        await refresh(libraryChanged: true)
    }
}
