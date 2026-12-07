import SwiftUI
import UIKit

private struct MonthRoute: Hashable {
    let date: Date?
    init(_ month: PhotoMonth) { date = month.date }
    var month: PhotoMonth { PhotoMonth(date: date, photos: []) }
}

private enum LibraryRoute: Hashable { case month(MonthRoute), similar, videos, photos, large, albums, emptyAlbums, album(String), collectionPhotos(MediaCollection), collectionVideos(MediaCollection) }

struct LibraryView: View {
    let model: LibraryModel
    @State private var path: [LibraryRoute] = []
    @State private var settings = false
    @State private var reviewingMarked = false
    @State private var choosingPeriod = false
    @State private var recoveringDeletion = false
    @State private var recoveringProgress = false
    @State private var restarting = false
    @State private var period: LibraryPeriod = .all
    @Environment(\.dynamicTypeSize) private var dynamicType
    private var albumWidth: CGFloat { dynamicType.isAccessibilitySize ? 236 : 145 }
    private var albumCoverHeight: CGFloat { dynamicType.isAccessibilitySize ? 96 : 84 }
    private var albumHeight: CGFloat { dynamicType.isAccessibilitySize ? 250 : 170 }

    private var visibleMonths: [PhotoMonth] { period.filter(model.months) }
    @AppStorage(TidyPreferences.videosKey) private var includeVideos = true

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Library").font(TidyFonts.display(36))
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("tidy.library.title")
                        Spacer()
                        GlassIconButton(glyph: "person.crop.circle", label: "Profile") { settings = true }
                            .accessibilityIdentifier("tidy.library.settings")
                    }
                    Text("Your camera roll").font(TidyFonts.ui(17, weight: 500))
                        .foregroundStyle(TidyTheme.muted).padding(.top, 6)
                    categoryFolders.padding(.top, 14)
                    albumSection.padding(.top, 20)
                    if model.storageError {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(model.notice ?? "Progress is unavailable. Deletion is disabled.")
                                .font(TidyFonts.ui(15)).foregroundStyle(TidyTheme.destructiveInk)
                            GlassTextButton(title: "Retry progress storage") { model.retryProgressStorage() }
                            if model.malformedProgress {
                                GlassTextButton(title: "Recover sorting history") { recoveringProgress = true }
                                    .accessibilityIdentifier("tidy.library.recoverProgress")
                            }
                        }
                        .padding(.top, 12)
                    }
                    if model.interrupted {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("A previous deletion was interrupted. Check Recently Deleted in Photos before continuing.")
                                .font(TidyFonts.ui(15)).foregroundStyle(TidyTheme.ink)
                            GlassTextButton(title: "I checked Photos") { recoveringDeletion = true }
                                .disabled(model.storageError)
                        }
                        .padding(.top, 12)
                    }
                    if model.access == .limited {
                        GlassTextButton(title: "Manage selected photos") { model.service.manageLimitedAccess() }
                            .padding(.top, 12)
                    }
                    if model.loading && model.months.isEmpty {
                        VStack(spacing: 16) {
                            AchievementCard(kind: .loading, title: "Getting your photos…")
                            ProgressView()
                        }.padding(.top, 24)
                    } else if model.months.isEmpty {
                        AchievementCard(kind: .empty, title: "Nothing to sort yet", detail: "New photos will appear here when you take them.")
                            .padding(.top, 30)
                    } else {
                        if visibleMonths.isEmpty {
                            periodHeader(title: "Months").padding(.top, 8).padding(.bottom, 8)
                            AchievementCard(kind: .empty, title: "No photos in this period")
                            GlassTextButton(title: "Show all months") { period = .all }.padding(.top, 10)
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                monthGroups
                            }.padding(.top, 20)
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 9).padding(.bottom, 20)
                .foregroundStyle(TidyTheme.ink)
            }
            // Keep scrolling content within its viewport above the fixed action row.
                bottomActions
            }
            .background(TidyTheme.canvas.ignoresSafeArea())
            .navigationDestination(for: LibraryRoute.self) { route in
                switch route {
                case .month(let month):
                    SortView(model: model, originalMonth: month.month, onBack: { path.removeAll() })
                case .similar:
                    SimilarView(model: model, onBack: { path.removeAll() })
                case .videos:
                    VideosView(model: model, onBack: { path.removeAll() })
                case .photos:
                    SortView(model: model, originalMonth: PhotoMonth(date: nil, photos: []), onBack: { path.removeAll() }, collection: MediaCollection(title: "Photos", ids: model.allPhotos.map(\.id)))
                case .large:
                    collectionBrowser(MediaCollection(title: "Large files", ids: model.largeMedia.map(\.id)), large: true)
                case .albums:
                    AlbumsBrowser(model: model, onBack: { popRoute() }, onAlbum: { path.append(albumRoute($0)) })
                case .emptyAlbums:
                    AlbumsBrowser(model: model, onBack: { popRoute() }, onAlbum: { path.append(albumRoute($0)) }, emptyOnly: true)
                case .album(let id):
                    if let album = model.metadata.albums.first(where: { $0.id == id }) {
                        collectionBrowser(MediaCollection(title: album.title, ids: album.assetIDs))
                    } else {
                        collectionBrowser(MediaCollection(title: "Album unavailable", ids: []))
                    }
                case .collectionPhotos(let collection):
                    SortView(model: model, originalMonth: PhotoMonth(date: nil, photos: []), onBack: { popRoute() }, collection: collection)
                case .collectionVideos(let collection):
                    VideosView(model: model, onBack: { popRoute() }, collection: collection)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $choosingPeriod) {
                LibraryPeriodPicker(months: model.months, selection: period) { selected in
                    period = selected
                    choosingPeriod = false
                }
            }
            .confirmationDialog("Continue sorting?", isPresented: $recoveringDeletion, titleVisibility: .visible) {
                Button("Continue") { model.acknowledgeInterrupted() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("This clears only the interrupted operation warning. No photos will be deleted or restored.") }
            .alert("Recover sorting history?", isPresented: $recoveringProgress) {
                Button("Start with empty history", role: .destructive) { model.recoverMalformedProgress() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Check Recently Deleted in Photos first. A copy of the unreadable history will stay on this device. Sorting decisions and statistics will start over. No photos will be deleted or restored.")
            }
            .alert("Sort again?", isPresented: $restarting) {
                Button("Start new pass") {
                    let ids = visibleMonths.flatMap(\.photos).map(\.id)
                    let collection = MediaCollection(title: period == .all ? "Photos" : period.title(in: model.months), ids: ids)
                    Task {
                        if await model.restartSorting(ids: Set(ids)) {
                            path = [.collectionPhotos(collection)]
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Start a new pass over previously kept photos in the selected period. Items marked for deletion stay in Review.")
            }
            .fullScreenCover(isPresented: $settings) {
                SettingsView(model: model, onClose: { settings = false })
            }
            .fullScreenCover(isPresented: $reviewingMarked) {
                MediaReviewView(model: model, scope: .mixed, onBack: { reviewingMarked = false }, onFinish: { reviewingMarked = false })
            }
        }
    }

    @ViewBuilder
    private var bottomActions: some View {
        let pending = model.reviewRecords(.mixed).count
        let nextMonth = visibleMonths.first { model.session(for: $0).currentAssetID != nil }
        let canRepeat = nextMonth == nil && visibleMonths.contains { model.session(for: $0).decisions.values.contains(.keep) }
        if pending > 0 || nextMonth != nil || canRepeat {
            Group {
                if nextMonth != nil || canRepeat {
                    if pending > 0 {
                        // The persistent CTA and review shortcut share one row.
                        // Larger accessibility sizes get an unclipped adaptive layout.
                        let layout = dynamicType.isAccessibilitySize
                            ? AnyLayout(VStackLayout(spacing: 8))
                            : AnyLayout(HStackLayout(spacing: 8))
                        layout {
                            PrimaryAction(title: canRepeat ? "Sort again" : "Continue sorting") {
                                if let nextMonth { path = [.month(MonthRoute(nextMonth))] }
                                else { restarting = true }
                            }
                            .accessibilityIdentifier(canRepeat ? "tidy.library.restart" : "tidy.library.continue")
                            .disabled(model.sortingBlocked)
                            Button {
                                reviewingMarked = true
                            } label: {
                                Text("Review \(pending)")
                                    .font(TidyFonts.ui(17, weight: 600))
                                    .fixedSize(horizontal: true, vertical: false)
                                    .frame(minHeight: 36)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .foregroundStyle(TidyTheme.ink)
                            .accessibilityLabel("Review \(pending) \(pending == 1 ? "item" : "items")")
                            .accessibilityIdentifier("tidy.library.review")
                            .disabled(model.sortingBlocked)
                        }
                    } else {
                        PrimaryAction(title: canRepeat ? "Sort again" : "Continue sorting") {
                            if let nextMonth { path = [.month(MonthRoute(nextMonth))] }
                            else { restarting = true }
                        }
                        .accessibilityIdentifier(canRepeat ? "tidy.library.restart" : "tidy.library.continue")
                        .disabled(model.sortingBlocked)
                    }
                } else {
                    PrimaryAction(title: "Review \(pending) \(pending == 1 ? "item" : "items")") { reviewingMarked = true }
                        .accessibilityIdentifier("tidy.library.review")
                        .disabled(model.sortingBlocked)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 10)
            .background(TidyTheme.canvas)
        }
    }

    private func albumRoute(_ album: MediaAlbum) -> LibraryRoute {
        let ids = Set(album.assetIDs)
        let photos = model.allPhotos.filter { ids.contains($0.id) }
        let videos = model.videos.filter { ids.contains($0.id) }
        if !photos.isEmpty && videos.isEmpty && photos.count == ids.count {
            return .collectionPhotos(MediaCollection(title: album.title, ids: album.assetIDs))
        }
        if !videos.isEmpty && photos.isEmpty && videos.count == ids.count {
            return .collectionVideos(MediaCollection(title: album.title, ids: album.assetIDs))
        }
        // Mixed, empty or changed albums keep the browser and its safe choice.
        return .album(album.id)
    }

    private func popRoute() {
        if !path.isEmpty { path.removeLast() }
    }

    private func collectionBrowser(_ collection: MediaCollection, large: Bool = false) -> some View {
        CollectionBrowser(model: model, collection: collection, onBack: { popRoute() },
                          onPhotos: { path.append(.collectionPhotos($0)) },
                          onVideos: { path.append(.collectionVideos($0)) }, isLarge: large)
    }

    private func folder(_ title: String, records: [PhotoRecord], symbol: String, color: UInt32, identifier: String, route: LibraryRoute, pending: Bool = false) -> some View {
        let ids = records.map(\.id)
        let count = model.collectionDecisions(Set(ids)).count
        return FolderCard(title: title, subtitle: pending && ids.isEmpty ? (model.metadataLoading ? "Calculating…" : "Check sizes") : model.displaySize(ids),
                          count: pending && ids.isEmpty ? (model.metadataLoading ? "Scanning" : "Check sizes") : "\(count)/\(ids.count) sorted", symbol: symbol, color: color) {
            path = [route]
        }.accessibilityIdentifier(identifier)
    }

    private var matchesFolder: some View {
        let ids = Set(model.matchGroups.flatMap { $0.photos.map(\.id) })
        return FolderCard(title: "Similar", subtitle: model.scanPhase == .ready ? model.displaySize(Array(ids)) : "Find matches",
                          count: model.scanPhase == .ready ? "\(ids.count) photos" : "Not checked",
                          symbol: "photo.stack", color: 0xE9DDF8) {
            path = [.similar]
        }.accessibilityIdentifier("tidy.library.similar")
    }

    private var categoryFolders: some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: dynamicType >= .accessibility2 ? 1 : 2), spacing: 8) {
            folder("Large files", records: model.largeMedia, symbol: "sparkles", color: 0xF5E5B1, identifier: "tidy.library.large", route: .large,
                   pending: model.metadataLoading || model.unknownSizeCount > 0)
            if includeVideos || !model.videoSession.queuedAssetIDs.isEmpty {
                folder("Videos", records: model.videos, symbol: "video", color: TidyTheme.videosSurfaceHex, identifier: "tidy.library.videos", route: .videos)
            }
            matchesFolder
            folder("Photos", records: model.allPhotos, symbol: "photo", color: TidyTheme.photosSurfaceHex, identifier: "tidy.library.photos", route: .photos)
            }
        }
    }

    private var albumSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("My albums").font(TidyFonts.display(24))
                Spacer()
                Button {
                    path = [.albums]
                } label: {
                    Text("See all")
                        .font(TidyFonts.ui(15, weight: 600))
                        .foregroundStyle(TidyTheme.ink)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tidy.library.albums")
            }
            if model.metadataLoading && model.metadata.albums.isEmpty {
                ProgressView().frame(maxWidth: .infinity, minHeight: 70)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    EqualHeightAlbumRow(cardWidth: albumWidth, spacing: 8) {
                        if model.access == .authorized {
                            let emptyCount = model.metadata.albums.filter(\.isActuallyEmpty).count
                            albumCard(title: "Empty albums",
                                      subtitle: nil,
                                      detail: "\(emptyCount) \(emptyCount == 1 ? "album" : "albums")",
                                      cover: nil) {
                                path = [.emptyAlbums]
                            }
                            .accessibilityIdentifier("tidy.library.album.empty")
                        }
                        ForEach(model.metadata.albums.filter { !$0.assetIDs.isEmpty }.prefix(12)) { album in
                            albumCard(title: album.title,
                                      subtitle: model.displaySize(album.assetIDs),
                                      detail: "\(album.assetIDs.count) \(album.assetIDs.count == 1 ? "item" : "items")",
                                      cover: album.coverID) {
                                path = [albumRoute(album)]
                            }
                            .accessibilityIdentifier("tidy.library.album.\(album.id)")
                        }
                    }
                }
            }
        }
    }

    // Both empty and populated albums share the same cover, insets, and row height.
    private func albumCard(title: String, subtitle: String?, detail: String, cover: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if let cover {
                        PhotoThumbnail(id: cover, service: model.service, fixture: model.fixture)
                    } else {
                        Image(systemName: "folder").font(.system(size: 32, weight: .medium))
                            .foregroundStyle(TidyTheme.muted)
                    }
                }
                .frame(width: albumWidth, height: albumCoverHeight)
                .clipShape(.rect(topLeadingRadius: TidyTheme.libraryCardRadius, topTrailingRadius: TidyTheme.libraryCardRadius))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(TidyFonts.ui(16, weight: 600))
                        .lineLimit(dynamicType.isAccessibilitySize ? nil : 1)
                    if let subtitle {
                        Text(subtitle).font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
                            .lineLimit(dynamicType.isAccessibilitySize ? nil : 1)
                    }
                    Text(detail).font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
            }
            .frame(width: albumWidth)
            .frame(minHeight: albumHeight, maxHeight: .infinity, alignment: .topLeading)
            .libraryCardSurface()
            .contentShape(.rect(cornerRadius: TidyTheme.libraryCardRadius))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private var periodButtonTitle: String {
        switch period {
        case .all: "All periods"
        case .year(let year): year
        case .month(let id):
            model.months.first(where: { $0.id == id })?.date?.formatted(.dateTime.month(.abbreviated)) ?? "Undated"
        }
    }

    private func periodHeader(title: String) -> some View {
        HStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("By month").accessibilityAddTraits(.isHeader)
                if title != "Months" {
                    Text(title).accessibilityAddTraits(.isHeader)
                }
            }
            .font(TidyFonts.display(24))
            .foregroundStyle(TidyTheme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .layoutPriority(1)
            Spacer(minLength: 0)
            Button { choosingPeriod = true } label: {
                Text(periodButtonTitle)
                    .font(TidyFonts.ui(14, weight: 600))
                    .foregroundStyle(TidyTheme.ink)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Filter period")
            .accessibilityValue(period.title(in: model.months))
            .accessibilityIdentifier("tidy.library.period")
        }
        .foregroundStyle(TidyTheme.ink)
        .frame(minHeight: 44)
    }

    private var monthGroups: some View {
        let years = visibleMonths.reduce(into: [String]()) { result, month in
            if !result.contains(month.year) { result.append(month.year) }
        }
        return LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(years, id: \.self) { year in
                VStack(spacing: 8) {
                    if year == years.first {
                        periodHeader(title: year)
                    } else {
                        Text(year).font(TidyFonts.display(24))
                            .foregroundStyle(TidyTheme.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(visibleMonths.filter { $0.year == year }) { month in
                        Button { path = [.month(MonthRoute(month))] } label: {
                            MonthCard(month: month, state: model.session(for: month), model: model)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("tidy.month.\(month.id)")
                    }
                }
            }
        }
    }
}

// Measure each card at its actual width, then propose the tallest height to all.
private struct EqualHeightAlbumRow: Layout {
    let cardWidth: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map {
            $0.sizeThatFits(ProposedViewSize(width: cardWidth, height: nil)).height
        }.max() ?? 0
        let width = CGFloat(subviews.count) * cardWidth + CGFloat(max(0, subviews.count - 1)) * spacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(index) * (cardWidth + spacing), y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: cardWidth, height: bounds.height)
            )
        }
    }
}

private struct MonthCard: View {
    let month: PhotoMonth
    let state: SortingSession
    let model: LibraryModel

    var body: some View {
        HStack(spacing: 14) {
            if let first = month.photos.first {
                PhotoThumbnail(id: first.id, service: model.service, fixture: model.fixture)
                    .frame(width: 76, height: 76).clipShape(.rect(cornerRadius: 14))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(month.title).font(TidyFonts.ui(20, weight: 600)).foregroundStyle(TidyTheme.ink)
                Text(state.decisions.isEmpty ? "\(month.photos.count) photos · Not started" : "\(state.decisions.count) of \(month.photos.count) sorted")
                    .font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
                TidyProgress(fraction: Double(state.decisions.count) / Double(max(1, month.photos.count)))
                    .frame(maxWidth: 190)
            }
            Spacer(minLength: 0)
            TidyGlyph(name: "ChevronRight").foregroundStyle(TidyTheme.disclosureInk)
        }
        .padding(12)
        .frame(minHeight: 100)
        .libraryCardSurface()
        .accessibilityElement(children: .combine)
    }
}
