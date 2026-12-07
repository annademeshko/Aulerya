import SwiftUI

struct CollectionBrowser: View {
    let model: LibraryModel
    let collection: MediaCollection
    let onBack: () -> Void
    let onPhotos: (MediaCollection) -> Void
    let onVideos: (MediaCollection) -> Void
    var isLarge = false
    @State private var cloudConfirmation = false
    @Environment(\.dynamicTypeSize) private var dynamicType

    private var records: [PhotoRecord] {
        if isLarge { return model.largeMedia }
        let map = Dictionary(uniqueKeysWithValues: model.allMedia.map { ($0.id, $0) })
        return collection.ids.compactMap { map[$0] }
    }

    var body: some View {
        VStack(spacing: 0) {
            MediaHeader(title: collection.title, identifier: "tidy.collection.back", onBack: onBack)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !records.isEmpty {
                        Text("\(records.count) \(records.count == 1 ? "item" : "items")").font(TidyFonts.display(30))
                        Text(model.displaySize(records.map(\.id)))
                            .font(TidyFonts.ui(17)).foregroundStyle(TidyTheme.muted)
                    }
                    if isLarge {
                        Text("10 MB or more · Largest first")
                            .font(TidyFonts.ui(14)).foregroundStyle(TidyTheme.muted)
                        if model.metadataLoading {
                            TidyProgress(fraction: Double(model.metadataChecked) / Double(max(1, model.metadataTotal)), height: 6)
                            Text("Checking \(model.metadataChecked) of \(model.metadataTotal) items").font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
                        } else if model.unknownSizeCount > 0 {
                            Text("\(model.unknownSizeCount) items still need a size check. Some may be in iCloud.")
                                .font(TidyFonts.ui(14)).foregroundStyle(TidyTheme.muted)
                            GlassTextButton(title: "Check remaining files") { cloudConfirmation = true }
                        }
                    }
                    if records.isEmpty {
                        AchievementCard(kind: isLarge && model.metadataLoading ? .loading : .empty,
                                        title: isLarge && model.metadataLoading ? "Looking for large files…" : isLarge && model.unknownSizeCount > 0 ? "No measured large files yet" : isLarge ? "No large files" : "Nothing here")
                    } else {
                        let photos = records.filter { !$0.isVideo }
                        let videos = records.filter(\.isVideo)
                        let layout = dynamicType.isAccessibilitySize
                            ? AnyLayout(VStackLayout(spacing: 8))
                            : AnyLayout(HStackLayout(spacing: 8))
                        layout {
                            if !photos.isEmpty {
                                mediaAction(records: photos, video: false) {
                                    onPhotos(MediaCollection(title: collection.title, ids: photos.map(\.id)))
                                }
                            }
                            if !videos.isEmpty {
                                mediaAction(records: videos, video: true) {
                                    onVideos(MediaCollection(title: collection.title, ids: videos.map(\.id)))
                                }
                            }
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                            ForEach(records) { record in
                                GeometryReader { proxy in
                                    PhotoThumbnail(id: record.id, service: model.service, fixture: model.fixture)
                                        .frame(width: proxy.size.width, height: proxy.size.width)
                                        .clipShape(.rect(cornerRadius: 12))
                                        .overlay(alignment: .bottomTrailing) {
                                            if isLarge || record.isVideo {
                                                Text(isLarge ? model.displaySize([record.id]) : record.durationLabel).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                                                    .padding(5).background(.black.opacity(0.65), in: .capsule).padding(5)
                                            }
                                        }
                                }.aspectRatio(1, contentMode: .fit)
                            }
                        }
                    }
                }.padding(20)
            }
        }
        .foregroundStyle(TidyTheme.ink)
        .background(TidyTheme.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("Check iCloud file sizes?", isPresented: $cloudConfirmation, titleVisibility: .visible) {
            Button("Check with iCloud") { model.retrySizes(network: true) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Photos may download original files to measure their sizes. This can use data. Aulerya does not retain copies.") }
    }

    // Only category choices use a pictogram; ordinary text CTAs have no glyph.
    private func mediaAction(records: [PhotoRecord], video: Bool, action: @escaping () -> Void) -> some View {
        let noun = video ? "Videos" : "Photos"
        return Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: video ? "video" : "photo")
                    .font(.system(size: 18, weight: .semibold))
                    .accessibilityHidden(true)
                Text("\(noun) \(records.count)")
                    .font(TidyFonts.ui(17, weight: 600))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .tint(TidyTheme.primaryTint)
        .accessibilityLabel("Sort \(records.count) \(video ? (records.count == 1 ? "video" : "videos") : (records.count == 1 ? "photo" : "photos"))")
        .accessibilityIdentifier(video ? "tidy.collection.videos" : "tidy.collection.photos")
    }
}

struct AlbumsBrowser: View {
    let model: LibraryModel
    let onBack: () -> Void
    let onAlbum: (MediaAlbum) -> Void
    var emptyOnly = false

    var body: some View {
        VStack(spacing: 0) {
            MediaHeader(title: emptyOnly ? "Empty albums" : "My albums", identifier: "tidy.albums.back", onBack: onBack)
            ScrollView {
                VStack(spacing: 8) {
                    if model.access == .limited {
                        Text("Only accessible photos and videos are shown. Albums may contain other items.").font(TidyFonts.ui(14)).foregroundStyle(TidyTheme.muted)
                    }
                    let albums = model.metadata.albums.filter { !emptyOnly || $0.isActuallyEmpty }
                    if albums.isEmpty {
                        AchievementCard(kind: .empty, title: "No albums here", detail: "Albums from Apple Photos appear here.")
                    }
                    ForEach(albums) { album in
                        Button { onAlbum(album) } label: {
                            HStack(spacing: 12) {
                                if let cover = album.coverID {
                                    PhotoThumbnail(id: cover, service: model.service, fixture: model.fixture)
                                        .frame(width: 64, height: 64).clipShape(.rect(cornerRadius: 14))
                                } else {
                                    Image(systemName: "folder").font(.system(size: 24, weight: .semibold))
                                        .frame(width: 64, height: 64)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(album.title).font(TidyFonts.ui(19, weight: 600))
                                    Text("\(album.assetIDs.count) items · \(model.displaySize(album.assetIDs))")
                                        .font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
                                }
                                Spacer()
                                TidyGlyph(name: "ChevronRight").foregroundStyle(TidyTheme.disclosureInk)
                            }
                            .padding(12).libraryCardSurface()
                        }.buttonStyle(.plain)
                    }
                }.padding(20)
            }
        }
        .foregroundStyle(TidyTheme.ink)
        .background(TidyTheme.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}
