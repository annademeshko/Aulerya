import SwiftUI

struct PhotoThumbnail: View {
    let id: String
    let service: PhotoLibrary
    var large = false
    var fixture = false
    var fit = false
    var warm = false
    var videoMatte = false
    var modified: Date? = nil
    var localOnly = false
    // Sorting previews preserve the full image without an opaque matte.
    var clearBackdrop = false
    private var cacheKey: NSString? { warm ? service.previewCacheKey(id: id, modified: modified, side: side, fit: fit) : nil }
    private var identity: String { "\(id)|\(modified?.timeIntervalSinceReferenceDate ?? 0)|\(Int(side))|\(fit)|\(localOnly)" }
    private var side: CGFloat { min(large ? 1400 : 360, (large ? 450 : 100) * scale) }
    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?
    @State private var loadedIdentity: String?
    @State private var unavailable = false
    @State private var retry = 0

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                (clearBackdrop ? Color.clear : videoMatte ? Color.black : TidyTheme.track)
                if fixture {
                    Image(["OnboardingLandscape", "OnboardingDog", "OnboardingBeach"][abs(id.utf8.reduce(0) { $0 + Int($1) }) % 3], bundle: .module)
                        .resizable().aspectRatio(contentMode: fit ? .fit : .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                } else if let image = (loadedIdentity == identity ? image : nil) ?? service.cachedPreview(cacheKey) {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: fit ? .fit : .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                } else if unavailable && loadedIdentity == identity {
                    if large {
                        GlassTextButton(title: "Retry preview") { retry += 1 }
                    } else { Image(systemName: "photo").foregroundStyle(TidyTheme.muted) }
                } else { ProgressView() }
            }
            .clipped()
            .contentShape(Rectangle())
        }
        .contentShape(Rectangle())
        .task(id: "\(identity)-\(retry)") {
            guard !fixture else { return }
            let key = cacheKey
            let previous = service.cachedPreview(key)
            image = previous
            loadedIdentity = identity
            unavailable = false
            // A warmed final image needs no second PhotoKit request.
            if previous != nil && service.hasFinalPreview(key) { return }
            let (request, events) = service.thumbnail(id: id, pixelSize: CGSize(width: side, height: side), network: large && !localOnly, fit: fit)
            defer { if let request { service.cancel(request) } }
            for await event in events {
                guard !Task.isCancelled else { return }
                switch event {
                case .image(let value, let final):
                    let oldPixels = (image?.size.width ?? 0) * (image?.size.height ?? 0) * pow(image?.scale ?? 1, 2)
                    let newPixels = value.size.width * value.size.height * pow(value.scale, 2)
                    if newPixels >= oldPixels {
                        let decoded = await value.byPreparingForDisplay() ?? value
                        guard !Task.isCancelled else { return }
                        var transaction = Transaction(animation: nil)
                        transaction.disablesAnimations = true
                        withTransaction(transaction) { image = decoded }
                        service.rememberPreview(decoded, final: final, key: key)
                    }
                case .unavailable: unavailable = image == nil
                }
            }
            if !Task.isCancelled && image == nil { unavailable = true }
        }
    }
}
