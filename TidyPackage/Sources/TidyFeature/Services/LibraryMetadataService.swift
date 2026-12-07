import Foundation
import Photos

// Counts streamed chunks without retaining originals or writing temporary files.
private final class ResourceByteCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes: Int64 = 0
    private var finished = false
    private var request: PHAssetResourceDataRequestID?
    private var continuation: CheckedContinuation<Int64?, Never>?

    func run(_ resource: PHAssetResource, network: Bool) async -> Int64? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let start = lock.withLock {
                    if finished { return false }
                    self.continuation = continuation
                    return true
                }
                guard start else { continuation.resume(returning: nil); return }
                let options = PHAssetResourceRequestOptions()
                options.isNetworkAccessAllowed = network
                let id = PHAssetResourceManager.default().requestData(for: resource, options: options, dataReceivedHandler: { data in
                    self.lock.withLock {
                        if !self.finished { self.bytes += Int64(data.count) }
                    }
                }, completionHandler: { error in self.finish(success: error == nil) })
                let cancel = lock.withLock { self.request = id; return self.finished && Task.isCancelled }
                if cancel { PHAssetResourceManager.default().cancelDataRequest(id) }
            }
        } onCancel: {
            self.finish(success: false)
            if let id = self.lock.withLock({ self.request }) { PHAssetResourceManager.default().cancelDataRequest(id) }
        }
    }

    private func finish(success: Bool) {
        let result: (CheckedContinuation<Int64?, Never>?, Int64?) = lock.withLock {
            guard !finished else { return (nil, nil) }
            finished = true
            let c = continuation
            continuation = nil
            return (c, success ? bytes : nil)
        }
        result.0?.resume(returning: result.1)
    }
}

enum LibraryMetadataService {
    nonisolated static func load(allowed: Set<String>, cached: [String: Int64] = [:], attempted: Set<String> = [],
                                 cachedAlbums: [MediaAlbum] = [], reloadAlbums: Bool = true, network: Bool = false,
                                 progress: @escaping @Sendable (LibraryMetadata, Set<String>) async -> Void = { _, _ in }) async -> LibraryMetadata {
        let job = Task.detached(priority: .utility) {
            var output = LibraryMetadata(sizes: cached.filter { allowed.contains($0.key) }, albums: reloadAlbums ? [] : cachedAlbums)
            var checked = attempted.intersection(allowed).union(output.sizes.keys)
            #if DEBUG && targetEnvironment(simulator)
            let forceStream = ProcessInfo.processInfo.arguments.contains("--tidy-deletion-qa") && ProcessInfo.processInfo.arguments.contains("--tidy-size-stream-qa")
            #else
            let forceStream = false
            #endif
            // Do not fetch or stream already measured/attempted resources on resume.
            let pending = allowed.subtracting(checked)
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: Array(pending), options: nil)
            func add(_ collection: PHAssetCollection) {
                guard !Task.isCancelled else { return }
                let options = PHFetchOptions()
                options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
                let result = PHAsset.fetchAssets(in: collection, options: options)
                var ids: [String] = []
                for i in 0..<result.count {
                    if Task.isCancelled { return }
                    let id = result.object(at: i).localIdentifier
                    if allowed.contains(id) { ids.append(id) }
                }
                output.albums.append(MediaAlbum(id: collection.localIdentifier, title: collection.localizedTitle ?? "Album", assetIDs: ids, isActuallyEmpty: collection.assetCollectionType == .album && result.count == 0))
            }
            if reloadAlbums {
                let favorites = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumFavorites, options: nil)
                for i in 0..<favorites.count { add(favorites.object(at: i)) }
                let albums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
                for i in 0..<albums.count { add(albums.object(at: i)) }
                var seen = Set<String>()
                output.albums = output.albums.filter { seen.insert($0.id).inserted }
            }
            guard !Task.isCancelled else { return output }
            await progress(output, checked)
            let clock = ContinuousClock()
            var lastPublication = clock.now
            for i in 0..<assets.count {
                if Task.isCancelled { return output }
                let asset = assets.object(at: i)
                let id = asset.localIdentifier
                if output.sizes[id] == nil {
                    let resources = PHAssetResource.assetResources(for: asset)
                    var total: Int64 = 0
                    var complete = !resources.isEmpty
                    for resource in resources {
                        if Task.isCancelled { return output }
                        var size: Int64?
                        if #available(iOS 27, *), !forceStream, let known = resource.dataSize, known > 0 {
                            size = Int64(known)
                        } else {
                            size = await ResourceByteCounter().run(resource, network: network)
                        }
                        guard let size, size > 0 else { complete = false; break }
                        total += size
                    }
                    if complete { output.sizes[id] = total }
                }
                guard !Task.isCancelled else { return output }
                checked.insert(id)
                if lastPublication.duration(to: clock.now) >= .milliseconds(350) {
                    await progress(output, checked)
                    lastPublication = clock.now
                }
            }
            // Missing resources are unknown, not zero; retry only on a later
            // explicit request, a changed record or a new process.
            guard !Task.isCancelled else { return output }
            checked.formUnion(pending)
            await progress(output, checked)
            return output
        }
        return await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
    }
}
