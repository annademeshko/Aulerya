import SwiftUI
import AVFoundation
import Photos
import UIKit

struct VideosView: View {
    let model: LibraryModel
    let onBack: () -> Void
    var collection: MediaCollection? = nil
    @State private var collectionHistory: [String] = []
    private var clips: [PhotoRecord] {
        guard let collection else { return model.videos }
        let byID = Dictionary(uniqueKeysWithValues: model.videos.map { ($0.id, $0) })
        return collection.ids.compactMap { byID[$0] }
    }
    private var scope: ReviewScope { collection.map { .collection(Set($0.ids)) } ?? .mixed }
    private var canUndo: Bool { collection == nil ? state.canUndo : collectionHistory.contains { state.decisions[$0] != nil } }
    @State private var requested: SortingSession.Decision?
    @State private var skipped = Set<String>()
    @State private var reviewing = false
    @State private var restarting = false
    @State private var exitAfterReview = false


    private var state: SortingSession {
        var state = model.videoSession
        if collection != nil { state.reconcile(assetIDs: clips.map(\.id)) }
        return state
    }
    private var record: PhotoRecord? {
        let decisions = state.decisions
        return clips.first { decisions[$0.id] == nil && !skipped.contains($0.id) }
    }
    private var reviewCount: Int { model.reviewRecords(scope).count }

    var body: some View {
        let clips = self.clips
        let state = self.state
        let decisions = state.decisions
        let pending = clips.filter { decisions[$0.id] == nil && !skipped.contains($0.id) }
        let reviewCount = self.reviewCount
        return VStack(spacing: 6) {
            VStack(spacing: 4) {
            Text("\(decisions.count) of \(clips.count) sorted")
                .font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
                .accessibilityIdentifier("tidy.video.progress")
            TidyProgress(fraction: Double(decisions.count) / Double(max(1, clips.count)), height: 6)
                .padding(.horizontal, 30)
            }
            .padding(.bottom, 3)
            if let record = pending.first {
                VideoPreview(record: record, next: pending.dropFirst().first, model: model, suspended: reviewing, requested: $requested,
                             onSkip: { skipped.insert(record.id) },
                             onSwipe: { decision in await decide(decision, record: record) })
                    .id(record.id)
                Text("\(record.date?.formatted(date: .abbreviated, time: .omitted) ?? "Date unavailable") · \(record.durationLabel)")
                    .font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
                    .accessibilityIdentifier("tidy.video.date")
                controls(count: reviewCount)
            } else {
                Spacer()
                AchievementCard(kind: clips.isEmpty ? .empty : !skipped.isEmpty ? .error : state.queuedAssetIDs.isEmpty ? .kept : .success,
                                title: clips.isEmpty ? "No videos to sort" : !skipped.isEmpty ? "Some videos skipped" : state.queuedAssetIDs.isEmpty ? "Everything stays" : "All sorted",
                                detail: !skipped.isEmpty ? "You can retry unavailable videos." : state.queuedAssetIDs.isEmpty ? nil : "Check your selection before deleting.")
                Spacer()
                if !skipped.isEmpty {
                    GlassTextButton(title: "Retry skipped videos") { skipped.removeAll() }
                }
                let canRestart = skipped.isEmpty && decisions.values.contains(.keep)
                if reviewCount > 0 {
                    if canRestart {
                        GlassTextButton(title: "Sort again") { restarting = true }
                            .accessibilityIdentifier("tidy.video.restart")
                            .disabled(model.sortingBlocked)
                    }
                    PrimaryAction(title: "Review \(reviewCount)") { reviewing = true }
                        .accessibilityIdentifier("tidy.video.review")
                        .disabled(model.sortingBlocked)
                } else if canRestart {
                    PrimaryAction(title: "Sort again") { restarting = true }
                        .accessibilityIdentifier("tidy.video.restart")
                        .disabled(model.sortingBlocked)
                    GlassTextButton(title: "Back to Library", action: onBack)
                } else {
                    PrimaryAction(title: "Back to Library", action: onBack)
                }
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 10)
        .safeAreaInset(edge: .top, spacing: 3) {
            HStack {
                GlassIconButton(glyph: "BackGlyph", label: "Back", action: onBack)
                    .accessibilityIdentifier("tidy.video.back")
                    .disabled(requested != nil || model.savingSwipe)
                Spacer()
                Text(collection?.title ?? "Videos").font(TidyFonts.ui(21, weight: 600)).accessibilityAddTraits(.isHeader)
                Spacer()
                GlassIconButton(glyph: "UndoGlyph", label: "Undo") { undo(); skipped.removeAll() }
                    .disabled(!canUndo || requested != nil || model.sortingBlocked)
                    .accessibilityIdentifier("tidy.video.undo")
            }
            .padding(.horizontal, 16).padding(.top, 4)
            .background(TidyTheme.canvas)
        }
        .foregroundStyle(TidyTheme.ink)
        .background(TidyTheme.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .alert(AppBrand.name, isPresented: Binding(get: { model.storageError && model.notice != nil && !reviewing }, set: { if !$0 { model.notice = nil } })) {
            Button("OK") { model.notice = nil }
        } message: { Text(model.notice ?? "") }
        .alert("Sort again?", isPresented: $restarting) {
            Button("Start new pass") {
                let ids = Set(self.clips.map(\.id))
                Task {
                    if await model.restartSorting(ids: ids) {
                        collectionHistory.removeAll()
                        skipped.removeAll()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Previously kept videos can be sorted again. Items marked for deletion stay in Review.")
        }
        .onAppear { model.setSortingActive(true) }
        .onDisappear { model.setSortingActive(false) }
        .fullScreenCover(isPresented: $reviewing, onDismiss: {
            if exitAfterReview { exitAfterReview = false; onBack() }
        }) {
            MediaReviewView(model: model, scope: scope, onBack: { reviewing = false }, onFinish: { exitAfterReview = true; reviewing = false })
        }

    }

    private func decide(_ decision: SortingSession.Decision, record: PhotoRecord) async -> Bool {
        let saved = await model.commitSwipe(decision, id: record.id, collection: collection != nil, video: true)
        if saved {
            if collection != nil { collectionHistory.append(record.id) }
            if TidyPreferences.hapticsEnabled { UISelectionFeedbackGenerator().selectionChanged() }
        }
        return saved
    }

    private func undo() {
        guard collection != nil else { model.undoVideo(); return }
        while let id = collectionHistory.popLast() {
            if state.decisions[id] != nil { model.undoInCollection([id]); return }
        }
    }

    private func controls(count: Int) -> some View {
        SortDecisionControls(prefix: "tidy.video", count: count,
                             onMark: { requested = .queuedForDeletion },
                             onReview: { reviewing = true },
                             onKeep: { requested = .keep },
                             disabled: model.sortingBlocked || requested != nil)
    }

}

private struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    let onReady: @MainActor (Bool) -> Void

    final class Surface: UIView {
        let playerLayer = AVPlayerLayer()
        private var observation: NSKeyValueObservation?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
            clipsToBounds = true
            playerLayer.videoGravity = .resizeAspect
            playerLayer.opacity = 0
            layer.addSublayer(playerLayer)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.frame = bounds
            CATransaction.commit()
        }

        func attach(_ player: AVPlayer, onReady: @escaping @MainActor (Bool) -> Void) {
            playerLayer.player = player
            observation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self, self.playerLayer.player != nil else { return }
                    let ready = self.playerLayer.isReadyForDisplay
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    self.playerLayer.opacity = ready ? 1 : 0
                    CATransaction.commit()
                    onReady(ready)
                }
            }
        }

        func detach() {
            observation?.invalidate()
            observation = nil
            playerLayer.player = nil
        }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface(frame: .zero)
        view.attach(player, onReady: onReady)
        return view
    }

    func updateUIView(_ uiView: Surface, context: Context) {
        if uiView.playerLayer.player !== player { uiView.attach(player, onReady: onReady) }
    }

    static func dismantleUIView(_ uiView: Surface, coordinator: ()) { uiView.detach() }
}

private struct VideoPreview: View {
    let record: PhotoRecord
    let next: PhotoRecord?
    let model: LibraryModel
    let suspended: Bool
    @Binding var requested: SortingSession.Decision?
    let onSkip: () -> Void
    let onSwipe: @MainActor (SortingSession.Decision) async -> Bool
    @State private var player = AVPlayer()
    @State private var request: PHImageRequestID?
    @State private var itemObservation: NSKeyValueObservation?
    @State private var token = UUID()
    @State private var loaded = false
    @State private var loading = true
    @State private var unavailable = false
    @State private var playing = false
    @State private var muted = true
    @State private var wantsPlayback = true
    @State private var firstFrameReady = false
    @State private var showLoading = false
    @State private var seekValue: Double = 0
    @State private var seeking = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var duration: Double { max(0.1, record.duration ?? 0) }

    var body: some View {
        VStack(spacing: 4) {
        SwipeDeck(label: "Current video", identifier: "tidy.video.card", requested: $requested, disabled: model.sortingBlocked || suspended, onDecision: { decision in
            pause()
            let saved = await onSwipe(decision)
            if !saved { resumePlaybackIfAllowed() }
            return saved
        }) {
            ZStack {
                PhotoThumbnail(id: record.id, service: model.service, large: true, fixture: model.fixture, fit: true, warm: true, modified: record.modified, clearBackdrop: true)
                    .allowsHitTesting(false)
                if !model.fixture {
                    PlayerSurface(player: player) { ready in firstFrameReady = ready }
                        .allowsHitTesting(false)
                }
            }
        } overlay: {
            ZStack {
                if (loading || (loaded && !firstFrameReady && !model.fixture)) && showLoading {
                    VStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text("Getting your video…").font(TidyFonts.ui(18, weight: 600))
                        Text("This video may be stored in iCloud.").font(TidyFonts.ui(13))
                        GlassTextButton(title: "Skip for now", action: onSkip)
                    }
                    .foregroundStyle(.white).padding(18)
                    .background(.black.opacity(0.65), in: .rect(cornerRadius: 22))
                    .accessibilityIdentifier("tidy.video.loading")
                } else if unavailable {
                    VStack(spacing: 12) {
                        Text("Video unavailable").font(TidyFonts.ui(18, weight: 600))
                        GlassTextButton(title: "Try again") { load() }
                        GlassTextButton(title: "Skip for now", action: onSkip)
                    }
                    .foregroundStyle(.white).padding(18)
                    .background(.black.opacity(0.65), in: .rect(cornerRadius: 22))
                }
            }
        } rear: {
            if let next {
                PhotoThumbnail(id: next.id, service: model.service, large: true, fixture: model.fixture, fit: true, warm: true, modified: next.modified, localOnly: true, clearBackdrop: true).id(next.id)
            }
        }
            // Playback controls never cover the fitted video frame.
            let ready = loaded && (firstFrameReady || model.fixture)
            timeline
                .opacity(ready ? 1 : 0)
                .allowsHitTesting(ready && requested == nil && !model.sortingBlocked && !suspended)
                .accessibilityHidden(!ready)
        }
        .task {
            load()
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            showLoading = true
        }
        .onDisappear { cancel() }
        .onChange(of: requested) { _, decision in
            if decision == nil { resumePlaybackIfAllowed() }
        }
        .onChange(of: suspended) { _, value in
            if value { pause() } else { resumePlaybackIfAllowed() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { pause(); muted = true; player.isMuted = true }
            else { resumePlaybackIfAllowed() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { notification in
            if let item = notification.object as? AVPlayerItem, item === player.currentItem {
                player.seek(to: .zero)
                if playing && !suspended && scenePhase == .active { player.play() }
            }
        }
    }

    private func playerControl(symbol: String, label: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 18, height: 18)
                .foregroundStyle(.white)
        }
        .buttonStyle(.glass(.regular.tint(.black.opacity(0.45))))
        .buttonBorderShape(.circle)
        .controlSize(.regular)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private var timeline: some View {
        HStack(spacing: 6) {
            playerControl(symbol: playing ? "pause.fill" : "play.fill",
                          label: playing ? "Pause" : "Play", identifier: "tidy.video.play") {
                if playing {
                    wantsPlayback = false
                    pause()
                } else {
                    wantsPlayback = true
                    resumePlaybackIfAllowed()
                }
            }
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                let current = player.currentTime().seconds
                let position = seeking ? seekValue : (current.isFinite ? min(duration, max(0, current)) : 0)
                VStack(spacing: 0) {
                    HStack {
                        Text(format(position))
                        Spacer()
                        Text(record.durationLabel)
                    }
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.white)
                    CompactPlaybackScrubber(value: position, duration: duration, onSeek: { value in
                        seekValue = value
                        player.seek(to: CMTime(seconds: value, preferredTimescale: 600))
                    }, onEditing: { editing in
                        if editing { seekValue = position }
                        seeking = editing
                    })
                }
            }
            playerControl(symbol: muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                          label: muted ? "Unmute" : "Mute", identifier: "tidy.video.sound") {
                muted.toggle()
                player.isMuted = muted
            }
        }
        .padding(.horizontal, 6)
        .background(.black.opacity(0.56), in: .capsule)
    }

    private func resumePlaybackIfAllowed() {
        guard wantsPlayback, loaded, !suspended, requested == nil, scenePhase == .active else { return }
        playing = true
        player.isMuted = muted
        if !model.fixture { player.play() }
    }

    private func format(_ time: Double) -> String {
        let value = Int(max(0, time))
        return String(format: "%d:%02d", value / 60, value % 60)
    }

    private func pause() {
        playing = false
        player.pause()
    }

    private func cancel() {
        token = UUID()
        itemObservation?.invalidate()
        itemObservation = nil
        if let request { model.service.cancel(request) }
        request = nil
        pause()
        player.replaceCurrentItem(with: nil)
    }

    private func load() {
        cancel()
        loaded = false
        loading = true
        unavailable = false
        firstFrameReady = false
        wantsPlayback = true
        muted = true
        player.isMuted = true
        if model.fixture { loaded = true; loading = false; resumePlaybackIfAllowed(); return }
        let ticket = token
        request = model.service.videoItem(id: record.id) { item in
            Task { @MainActor in
                guard ticket == token else { return }
                request = nil
                loading = false
                if let item {
                    player.replaceCurrentItem(with: item)
                    loaded = true
                    itemObservation = item.observe(\.status, options: [.initial, .new]) { item, _ in
                        guard item.status == .failed else { return }
                        Task { @MainActor in
                            guard ticket == token else { return }
                            pause()
                            loaded = false
                            loading = false
                            unavailable = true
                            player.replaceCurrentItem(with: nil)
                        }
                    }
                    resumePlaybackIfAllowed()
                } else { unavailable = true }
            }
        }
    }
}


// Thin visual track, separate 44pt gesture/accessibility target.
private struct CompactPlaybackScrubber: View {
    let value: Double
    let duration: Double
    let onSeek: (Double) -> Void
    let onEditing: (Bool) -> Void
    @GestureState private var dragging = false
    var body: some View {
        GeometryReader { geometry in
            let fraction = max(0, min(1, value / max(0.1, duration)))
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: 0x51465F)).frame(height: 2)
                Capsule().fill(TidyTheme.playbackFill).frame(width: max(0, geometry.size.width * fraction), height: 2)
                Circle().fill(.white).frame(width: dragging ? 10 : 7, height: dragging ? 10 : 7)
                    .offset(x: max(0, min(geometry.size.width - 7, geometry.size.width * fraction - 3.5)))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($dragging) { _, state, _ in state = true }
                .onChanged { gesture in
                    onSeek(max(0, min(1, gesture.location.x / max(1, geometry.size.width))) * duration)
                }.onEnded { _ in onEditing(false) })
            .onChange(of: dragging) { _, active in onEditing(active) }
        }
        .frame(height: 32)
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Int(value)) seconds of \(Int(duration))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSeek(min(duration, value + 5))
            case .decrement: onSeek(max(0, value - 5))
            @unknown default: break
            }
        }
    }
}
