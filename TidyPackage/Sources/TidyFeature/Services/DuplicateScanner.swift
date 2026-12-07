import Foundation
import Photos
import CryptoKit
import CoreGraphics
import UIKit

struct DuplicateGroup: Identifiable, Hashable, Sendable {
    let photos: [PhotoRecord]
    let exact: Bool
    var id: String { (exact ? "exact:" : "similar:") + photos.map { "\($0.id):\($0.modified?.timeIntervalSinceReferenceDate ?? 0)" }.sorted().joined(separator: "|") }
    var suggestedKeeper: String? {
        photos.sorted {
            if $0.favorite != $1.favorite { return $0.favorite }
            let a = $0.date ?? .distantFuture, b = $1.date ?? .distantFuture
            return a == b ? $0.id < $1.id : a < b
        }.first?.id
    }
    var suggestedSelection: Set<String> {
        guard exact else { return [] }
        return Set(photos.filter { !$0.favorite && $0.id != suggestedKeeper }.map(\.id))
    }
    func safeSelection(_ ids: Set<String>) -> Set<String> {
        let allowed = ids.intersection(photos.map(\.id))
        if allowed.count == photos.count, let keeper = suggestedKeeper { return allowed.subtracting([keeper]) }
        return allowed
    }
}

struct DuplicateScan: Sendable {
    var exact: [DuplicateGroup] = []
    var similar: [DuplicateGroup] = []
    var skipped = 0
    var total = 0
    var comparisonLimited = 0
}

struct VisualFingerprint: Sendable {
    let bits: UInt64
    let red: Int
    let green: Int
    let blue: Int
    // Normalized, low-resolution spatial color samples. No originals are retained.
    var samples: [UInt8] = []

    func matches(_ other: Self, nearby: Bool = true) -> Bool {
        let distance = (bits ^ other.bits).nonzeroBitCount
        let colorLimit = nearby ? 24 : 18
        guard distance <= 6, abs(red - other.red) <= colorLimit,
              abs(green - other.green) <= colorLimit, abs(blue - other.blue) <= colorLimit else { return false }
        guard !samples.isEmpty, samples.count == other.samples.count else { return nearby }
        let error = zip(samples, other.samples).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        return error <= samples.count * (nearby ? 24 : 13)
    }
}

enum DuplicateMatching {
    static func protectGroupKeepers(_ ids: Set<String>, groups: [DuplicateGroup]) -> Set<String> {
        var safe = ids
        for group in groups {
            if group.photos.allSatisfy({ safe.contains($0.id) }), let keeper = group.suggestedKeeper {
                safe.remove(keeper)
            }
        }
        return safe
    }

    static func exactGroups(_ records: [PhotoRecord], digests: [String: String]) -> [DuplicateGroup] {
        let eligible = records.filter { digests[$0.id] != nil }
        let groups = Dictionary(grouping: eligible) { "\($0.width)x\($0.height):\(digests[$0.id]!)" }
        return groups.values.filter { $0.count > 1 }.map {
            DuplicateGroup(photos: $0.sorted { $0.id < $1.id }, exact: true)
        }.sorted { ($0.photos.first?.date ?? .distantPast) > ($1.photos.first?.date ?? .distantPast) }
    }

    // Compare one representative of an exact group with other encodings. This
    // avoids missing visually matching copies while keeping groups manageable.
    static func similarCandidates(_ records: [PhotoRecord], exact: [DuplicateGroup]) -> [PhotoRecord] {
        let exactIDs = Set(exact.flatMap { $0.photos.map(\.id) })
        let representatives = Set(exact.compactMap(\.suggestedKeeper))
        return records.filter { !exactIDs.contains($0.id) || representatives.contains($0.id) }
    }

    // Eight disjoint 8-bit bands: a 64-bit hash differing in at most six bits
    // must share at least one band. Index all dates, including undated imports.
    // Candidate caps prevent pathological flat-image libraries from monopolizing CPU.
    static func similarGroups(_ records: [PhotoRecord], fingerprints: [String: VisualFingerprint]) -> [DuplicateGroup] {
        detailedSimilarGroups(records, fingerprints: fingerprints).groups
    }

    static func detailedSimilarGroups(_ records: [PhotoRecord], fingerprints: [String: VisualFingerprint]) -> (groups: [DuplicateGroup], limited: Int) {
        let ordered = records.filter { $0.width > 0 && $0.height > 0 && fingerprints[$0.id] != nil }
            .sorted {
                let a = $0.date ?? .distantPast, b = $1.date ?? .distantPast
                return a == b ? $0.id < $1.id : a > b
            }
        func bands(_ hash: UInt64) -> [Int] {
            (0..<8).map { $0 * 256 + Int((hash >> ($0 * 8)) & 255) }
        }
        var index: [Int: [Int]] = [:]
        for (i, record) in ordered.enumerated() {
            if let fingerprint = fingerprints[record.id] {
                for band in bands(fingerprint.bits) { index[band, default: []].append(i) }
            }
        }
        func matches(_ a: PhotoRecord, _ b: PhotoRecord) -> Bool {
            guard let x = fingerprints[a.id], let y = fingerprints[b.id] else { return false }
            let nearby = a.date.flatMap { date in b.date.map { abs($0.timeIntervalSince(date)) <= 120 } } ?? false
            let ratio = Double(a.width) / Double(a.height)
            let other = Double(b.width) / Double(b.height)
            return abs(ratio / other - 1) <= 0.06 && x.matches(y, nearby: nearby)
        }
        var groups: [DuplicateGroup] = []
        var used = Set<Int>()
        var limited = 0
        for i in ordered.indices {
            if Task.isCancelled { break }
            let first = ordered[i]
            guard !used.contains(i), let fingerprint = fingerprints[first.id] else { continue }
            var candidates = Set<Int>()
            var truncated = false
            for band in bands(fingerprint.bits) {
                guard let bucket = index[band] else { continue }
                // Binary-search to avoid rescanning long prefixes of common hash bands.
                var lo = 0, hi = bucket.count
                while lo < hi {
                    let mid = (lo + hi) / 2
                    if bucket[mid] <= i { lo = mid + 1 } else { hi = mid }
                }
                let end = min(lo + 512, bucket.count)
                if end < bucket.count { truncated = true }
                candidates.formUnion(bucket[lo..<end])
            }
            if truncated { limited += 1 }
            var members = [i]
            for j in candidates.sorted() {
                if Task.isCancelled { break }
                if members.count >= 64 { limited += 1; break }
                guard !used.contains(j), matches(first, ordered[j]),
                      members.allSatisfy({ matches(ordered[$0], ordered[j]) }) else { continue }
                members.append(j)
            }
            if members.count > 1 {
                used.formUnion(members)
                groups.append(DuplicateGroup(photos: members.map { ordered[$0] }, exact: false))
            }
        }
        return (groups, limited)
    }
}

// Hash resource chunks without keeping an original image or temporary file in memory.
private final class ResourceHasher: @unchecked Sendable {
    private let lock = NSLock()
    private var hash = SHA256()
    private var request: PHAssetResourceDataRequestID?
    private var continuation: CheckedContinuation<String?, Never>?
    private var finished = false

    func run(_ resource: PHAssetResource, network: Bool) async -> String? {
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
                    self.lock.withLock { if !self.finished { self.hash.update(data: data) } }
                }, completionHandler: { error in
                    self.complete(success: error == nil)
                })
                let cancel = lock.withLock {
                    self.request = id
                    return self.finished && Task.isCancelled
                }
                if cancel { PHAssetResourceManager.default().cancelDataRequest(id) }
            }
        } onCancel: { self.cancel() }
    }

    private func complete(success: Bool) {
        let result: (CheckedContinuation<String?, Never>?, String?) = lock.withLock {
            guard !finished else { return (nil, nil) }
            finished = true
            let digest = success ? hash.finalize().map { String(format: "%02x", $0) }.joined() : nil
            let c = continuation
            continuation = nil
            return (c, digest)
        }
        result.0?.resume(returning: result.1)
    }

    private func cancel() {
        complete(success: false)
        if let id = lock.withLock({ request }) { PHAssetResourceManager.default().cancelDataRequest(id) }
    }
}

enum DuplicateScanner {
    static func scan(_ photos: [PhotoRecord], network: Bool = false, progress: @escaping @Sendable (Int, Int) async -> Void = { _, _ in }) async -> DuplicateScan {
        let job = Task.detached(priority: .utility) { await perform(photos, network: network, progress: progress) }
        return await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
    }

    private static func perform(_ photos: [PhotoRecord], network: Bool, progress: @escaping @Sendable (Int, Int) async -> Void) async -> DuplicateScan {
        let ids = photos.map(\.id)
        var result = DuplicateScan(total: photos.count)
        guard !ids.isEmpty else { return result }
        let dimensions = Dictionary(grouping: photos) { "\($0.width)x\($0.height)" }
        let exactCandidates = Set(dimensions.values.filter { $0.count > 1 }.flatMap { $0.map(\.id) })
        var digests: [String: String] = [:]
        var fingerprints: [String: VisualFingerprint] = [:]
        var skipped = Set<String>()
        for (offset, record) in photos.enumerated() {
            if Task.isCancelled { return result }
            if offset % 16 == 0 { await progress(offset, photos.count) }
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [record.id], options: nil).firstObject,
                  PhotoLibrary.record(asset) == record else { skipped.insert(record.id); continue }
            if exactCandidates.contains(record.id) {
                let resources = PHAssetResource.assetResources(for: asset)
                if resources.count == 1, let resource = resources.first, resource.type == .photo,
                   let digest = await ResourceHasher().run(resource, network: network) {
                    digests[record.id] = digest
                } else { skipped.insert(record.id) }
            }
            if Task.isCancelled { return result }
            if let image = await preview(asset, network: network),
               let fingerprint = autoreleasepool(invoking: { self.fingerprint(image) }) {
                fingerprints[record.id] = fingerprint
            } else { skipped.insert(record.id) }
        }
        await progress(photos.count, photos.count)
        result.exact = DuplicateMatching.exactGroups(photos, digests: digests)
        let candidates = DuplicateMatching.similarCandidates(photos, exact: result.exact)
        let similar = DuplicateMatching.detailedSimilarGroups(candidates, fingerprints: fingerprints)
        result.similar = similar.groups
        result.comparisonLimited = similar.limited
        result.skipped = skipped.count
        return result
    }

    // Async, cancellable PhotoKit preview. No implicit network unless explicitly requested.
    private static func preview(_ asset: PHAsset, network: Bool) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.version = .current
        options.isNetworkAccessAllowed = network
        let (stream, continuation) = AsyncStream<UIImage>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let id = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 96, height: 96), contentMode: .aspectFit, options: options) { image, info in
            if info?[PHImageResultIsDegradedKey] as? Bool == true { return }
            if let image, info?[PHImageCancelledKey] as? Bool != true { continuation.yield(image) }
            continuation.finish()
        }
        return await withTaskCancellationHandler {
            var iterator = stream.makeAsyncIterator()
            return await iterator.next()
        } onCancel: {
            PHImageManager.default().cancelImageRequest(id)
            continuation.finish()
        }
    }

    private static func fingerprint(_ image: UIImage) -> VisualFingerprint? {
        // UIImage.draw respects stored orientation, unlike using cgImage alone.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let normalized = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32), format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
            image.draw(in: CGRect(x: 0, y: 0, width: 32, height: 32))
        }
        guard let cg = normalized.cgImage else { return nil }
        func sample(width: Int, height: Int) -> [UInt8]? {
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let rendered = pixels.withUnsafeMutableBytes { bytes -> Bool in
                guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.interpolationQuality = .medium
                context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            return rendered ? pixels : nil
        }
        guard let pixels = sample(width: 9, height: 8), let spatial = sample(width: 16, height: 16) else { return nil }
        func luma(_ index: Int) -> Int { Int(pixels[index]) * 3 + Int(pixels[index + 1]) * 6 + Int(pixels[index + 2]) }
        var bits: UInt64 = 0
        for y in 0..<8 { for x in 0..<8 {
            let i = (y * 9 + x) * 4
            if luma(i) > luma(i + 4) { bits |= UInt64(1) << (y * 8 + x) }
        }}
        var r = 0, g = 0, b = 0
        var samples: [UInt8] = []
        samples.reserveCapacity(768)
        for i in stride(from: 0, to: spatial.count, by: 4) {
            r += Int(spatial[i]); g += Int(spatial[i+1]); b += Int(spatial[i+2])
            samples.append(contentsOf: spatial[i..<(i+3)])
        }
        return VisualFingerprint(bits: bits, red: r/256, green: g/256, blue: b/256, samples: samples)
    }
}
