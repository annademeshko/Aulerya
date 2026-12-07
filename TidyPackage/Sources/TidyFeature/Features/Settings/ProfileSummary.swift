import SwiftUI

struct ProfileSummary: View {
    let model: LibraryModel
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.scenePhase) private var scenePhase
    @State private var availableBytes: Int64?

    private func bytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .decimal) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            mediaLibrary
            let metrics = dynamicType >= .accessibility2 ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            metrics {
                metric(title: "Deleted items", value: "\(model.confirmedDeleted)", icon: "trash", background: 0xE9DDF8)
                metric(title: "Deleted media size", value: model.measuredDeletedBytes.map { (model.measuredDeletedCount < model.confirmedDeleted ? "≥ " : "") + bytes($0) } ?? (model.confirmedDeleted == 0 ? bytes(0) : "—"), icon: "chart.pie", background: 0xE5EFCE)
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            if model.fixture {
                availableBytes = 200_000_000
            } else {
                let value = await Task.detached(priority: .utility) { DeviceFreeSpace.read() }.value
                guard !Task.isCancelled else { return }
                availableBytes = value
            }
        }
    }

    private var mediaLibrary: some View {
        let photos = model.sizeSummary(model.allPhotos.map(\.id))
        let videos = model.sizeSummary(model.videos.map(\.id))
        let comparison = StorageComparison(photos: photos.bytes, videos: videos.bytes, available: availableBytes)
        let colors = [TidyTheme.storagePhotos, TidyTheme.storageVideos, TidyTheme.storageAvailable]
        return VStack(alignment: .leading, spacing: 10) {
            Text("Media & free space")
                .font(TidyFonts.ui(19, weight: 700))
                .accessibilityAddTraits(.isHeader)
            if let fractions = comparison.fractions {
                GeometryReader { proxy in
                    HStack(spacing: 0) {
                        ForEach(fractions.indices, id: \.self) { index in
                            Rectangle().fill(colors[index])
                                .frame(width: proxy.size.width * fractions[index])
                        }
                    }
                    .clipShape(.capsule)
                }
                .frame(height: 12)
                .accessibilityHidden(true)
            }
            let layout = dynamicType.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            layout {
                storageMetric("Photos", value: sizeText(photos), tint: colors[0], identifier: "tidy.profile.media.photos")
                storageMetric("Videos", value: sizeText(videos), tint: colors[1], identifier: "tidy.profile.media.videos")
                storageMetric("Available", value: availableBytes.map(bytes) ?? "—", tint: colors[2], identifier: "tidy.profile.storage.available")
            }
            if photos.known + videos.known < photos.total + videos.total {
                Text(model.metadataLoading ? "Measuring media…" : "Some media sizes unavailable.")
                    .font(TidyFonts.ui(12)).foregroundStyle(TidyTheme.muted)
            }
            Text(model.access == .limited
                 ? "Selected media only. iCloud may be included. Other storage not shown."
                 : "Media sizes may include iCloud. Other storage not shown.")
                .font(TidyFonts.ui(12)).foregroundStyle(TidyTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(TidyTheme.storageOverviewSurface, in: .rect(cornerRadius: TidyTheme.libraryCardRadius))
    }

    private func storageMetric(_ title: String, value: String, tint: Color, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(tint)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(title).font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
            }
            Text(value).font(TidyFonts.ui(17, weight: 700))
                .foregroundStyle(TidyTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(identifier)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sizeText(_ summary: MediaSizeSummary) -> String {
        if summary.total > 0 && summary.known == 0 && model.metadataLoading { return "Calculating…" }
        return summary.text
    }

    private func metric(title: String, value: String, icon: String, background: UInt32) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(TidyTheme.accentInk).accessibilityHidden(true)
            Text(value).font(TidyFonts.display(25)).minimumScaleFactor(0.65).lineLimit(1)
            Text(title).font(TidyFonts.ui(14, weight: 500))
        }
        .foregroundStyle(TidyTheme.semanticInk)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        .padding(14).background(TidyTheme.semanticSurface(background), in: .rect(cornerRadius: 22))
    }
}
