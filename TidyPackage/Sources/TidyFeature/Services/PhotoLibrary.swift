import Foundation
import Photos
import PhotosUI
import UIKit
import AVFoundation

enum PhotoAccess: Equatable, Sendable {
    case notDetermined, authorized, limited, denied, restricted, unknown

    init(_ status: PHAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .authorized: self = .authorized
        case .limited: self = .limited
        case .denied: self = .denied
        case .restricted: self = .restricted
        @unknown default: self = .unknown
        }
    }

    var canRead: Bool { self == .authorized || self == .limited }
}

private final class LibraryChangeObserver: NSObject, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    let notify: @Sendable () -> Void
    init(notify: @escaping @Sendable () -> Void) { self.notify = notify }
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) { notify() }
}

enum DeletionFailure: LocalizedError {
    case accessChanged, selectionChanged
    var errorDescription: String? {
        switch self {
        case .accessChanged: "Photo access changed. Check permissions and review again."
        case .selectionChanged: "Some selected photos are unavailable or cannot be deleted. Review the current selection again."
        }
    }
}

enum ThumbnailEvent: Sendable {
    case image(UIImage, final: Bool)
    case unavailable
}

private final class CachedSwipePreview {
    let image: UIImage
    let final: Bool
    init(image: UIImage, final: Bool) { self.image = image; self.final = final }
}

@MainActor
final class PhotoLibrary {
    private let images = PHCachingImageManager()
    private let swipePreviews: NSCache<NSString, CachedSwipePreview> = {
        let cache = NSCache<NSString, CachedSwipePreview>()
        cache.countLimit = 6
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()

    // Only keep a small in-memory set of screen-sized swipe previews.
    // Validate current permission and modification date before reuse.
    // Key construction is pure; SwiftUI body must not fetch PhotoKit assets.
    func previewCacheKey(id: String, modified: Date?, side: CGFloat, fit: Bool) -> NSString {
        "\(id)|\(modified?.timeIntervalSinceReferenceDate ?? 0)|\(Int(side))|\(fit)" as NSString
    }

    func cachedPreview(_ key: NSString?) -> UIImage? {
        guard access.canRead, let key else { return nil }
        return swipePreviews.object(forKey: key)?.image
    }

    func hasFinalPreview(_ key: NSString?) -> Bool {
        guard access.canRead, let key else { return false }
        return swipePreviews.object(forKey: key)?.final == true
    }

    func rememberPreview(_ image: UIImage, final: Bool, key: NSString?) {
        guard access.canRead, let key else { return }
        if swipePreviews.object(forKey: key)?.final == true && !final { return }
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? Int(image.size.width * image.scale * image.size.height * image.scale * 4)
        swipePreviews.setObject(CachedSwipePreview(image: image, final: final), forKey: key, cost: cost)
    }

    func clearSwipePreviews() { swipePreviews.removeAllObjects() }

    // Destructive QA must never target preloaded or personal media.
    nonisolated static func allowedInQA(_ asset: PHAsset) -> Bool {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--tidy-deletion-qa") {
            return PHAssetResource.assetResources(for: asset).contains {
                ["tidy-qa-delete-a.png", "tidy-qa-delete-b.png", "tidy-qa-duplicate-a.png", "tidy-qa-duplicate-b.png", "tidy-qa-video.mp4"].contains($0.originalFilename)
            }
        }
        #endif
        return true
    }

    var access: PhotoAccess { PhotoAccess(PHPhotoLibrary.authorizationStatus(for: .readWrite)) }

    func requestAccess() async -> PhotoAccess {
        PhotoAccess(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
    }

    nonisolated static func record(_ asset: PHAsset) -> PhotoRecord {
        PhotoRecord(id: asset.localIdentifier, date: asset.creationDate,
                    width: asset.pixelWidth, height: asset.pixelHeight,
                    modified: asset.modificationDate, favorite: asset.isFavorite,
                    duration: asset.mediaType == .video ? asset.duration : nil)
    }

    func months() async -> [PhotoMonth] {
        guard access.canRead else { return [] }
        let job = Task.detached(priority: .userInitiated) {
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            let result = PHAsset.fetchAssets(with: .image, options: options)
            var records: [PhotoRecord] = []
            records.reserveCapacity(result.count)
            for index in 0..<result.count {
                if Task.isCancelled { return [] as [PhotoMonth] }
                let asset = result.object(at: index)
                guard Self.allowedInQA(asset), !asset.mediaSubtypes.contains(.photoLive), !asset.representsBurst else { continue }
                records.append(Self.record(asset))
            }
            return PhotoMonth.group(records)
        }
        let result = await withTaskCancellationHandler {
            await job.value
        } onCancel: { job.cancel() }
        return access.canRead ? result : []
    }

    func videos() async -> [PhotoRecord] {
        guard access.canRead else { return [] }
        let job = Task.detached(priority: .userInitiated) {
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            let result = PHAsset.fetchAssets(with: .video, options: options)
            var records: [PhotoRecord] = []
            for index in 0..<result.count {
                if Task.isCancelled { return [] as [PhotoRecord] }
                let asset = result.object(at: index)
                guard Self.allowedInQA(asset) else { continue }
                records.append(Self.record(asset))
            }
            return records
        }
        let records = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
        return access.canRead ? records : []
    }

    func videoItem(id: String, completion: @escaping @Sendable (AVPlayerItem?) -> Void) -> PHImageRequestID? {
        guard access.canRead, let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
              asset.mediaType == .video else { completion(nil); return nil }
        let options = PHVideoRequestOptions()
        options.deliveryMode = .mediumQualityFormat
        options.isNetworkAccessAllowed = true
        return images.requestPlayerItem(forVideo: asset, options: options) { item, info in
            guard info?[PHImageCancelledKey] as? Bool != true else { return }
            completion(item)
        }
    }

    nonisolated func deleteReviewed(_ ids: [String], expected: [PhotoRecord] = [], protected: [PhotoRecord] = []) async throws {
        guard PhotoAccess(PHPhotoLibrary.authorizationStatus(for: .readWrite)).canRead else { throw DeletionFailure.accessChanged }
        let unique = Set(ids)
        guard !unique.isEmpty, unique.count == ids.count else { throw DeletionFailure.selectionChanged }
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        guard fetched.count == unique.count else { throw DeletionFailure.selectionChanged }
        let records = Dictionary(uniqueKeysWithValues: expected.map { ($0.id, $0) })
        var actual = Set<String>()
        for index in 0..<fetched.count {
            let asset = fetched.object(at: index)
            guard Self.allowedInQA(asset),
                  (asset.mediaType == .video || (asset.mediaType == .image && !asset.mediaSubtypes.contains(.photoLive) && !asset.representsBurst)),
                  asset.canPerform(.delete) else { throw DeletionFailure.selectionChanged }
            if let record = records[asset.localIdentifier], Self.record(asset) != record {
                throw DeletionFailure.selectionChanged
            }
            actual.insert(asset.localIdentifier)
        }
        guard actual == unique, PhotoAccess(PHPhotoLibrary.authorizationStatus(for: .readWrite)).canRead else { throw DeletionFailure.selectionChanged }
        // Verify that the copy being kept still exists and has not changed.
        if !protected.isEmpty {
            let protectedIDs = Set(protected.map(\.id))
            guard protectedIDs.isDisjoint(with: unique) else { throw DeletionFailure.selectionChanged }
            let keepers = PHAsset.fetchAssets(withLocalIdentifiers: Array(protectedIDs), options: nil)
            guard keepers.count == protectedIDs.count else { throw DeletionFailure.selectionChanged }
            let expectedKeepers = Dictionary(uniqueKeysWithValues: protected.map { ($0.id, $0) })
            for index in 0..<keepers.count {
                let asset = keepers.object(at: index)
                guard expectedKeepers[asset.localIdentifier] == Self.record(asset) else { throw DeletionFailure.selectionChanged }
            }
        }
        // Only the exact reviewed, freshly fetched set is submitted. PhotoKit presents its own confirmation.
        let changes: @Sendable () -> Void = {
            PHAssetChangeRequest.deleteAssets(fetched)
        }
        try await PHPhotoLibrary.shared().performChanges(changes)
    }

    func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let observer = LibraryChangeObserver { continuation.yield(()) }
            PHPhotoLibrary.shared().register(observer)
            continuation.onTermination = { _ in
                PHPhotoLibrary.shared().unregisterChangeObserver(observer)
            }
        }
    }

    func thumbnail(id: String, pixelSize: CGSize, network: Bool = false, fit: Bool = false) -> (PHImageRequestID?, AsyncStream<ThumbnailEvent>) {
        let (stream, continuation) = AsyncStream<ThumbnailEvent>.makeStream(bufferingPolicy: .bufferingNewest(2))
        guard access.canRead, let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            continuation.yield(.unavailable)
            continuation.finish()
            return (nil, stream)
        }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = network
        let requestID = images.requestImage(for: asset, targetSize: pixelSize, contentMode: fit ? .aspectFit : .aspectFill, options: options) { image, info in
            let cancelled = info?[PHImageCancelledKey] as? Bool ?? false
            let degraded = info?[PHImageResultIsDegradedKey] as? Bool ?? false
            if cancelled { continuation.finish(); return }
            if let image { continuation.yield(.image(image, final: !degraded)) }
            else if !degraded { continuation.yield(.unavailable) }
            if !degraded { continuation.finish() }
        }
        return (requestID, stream)
    }

    func cancel(_ id: PHImageRequestID) { images.cancelImageRequest(id) }

    func manageLimitedAccess() {
        guard access == .limited,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }),
              var controller = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return }
        while let presented = controller.presentedViewController { controller = presented }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: controller)
    }
}
