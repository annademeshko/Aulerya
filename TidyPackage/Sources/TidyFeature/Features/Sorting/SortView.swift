import SwiftUI
import UIKit

struct SortView: View {
    let model: LibraryModel
    let originalMonth: PhotoMonth
    let onBack: () -> Void
    var collection: MediaCollection? = nil
    @State private var collectionHistory: [String] = []
    private var title: String { collection?.title ?? month.title }
    private var photos: [PhotoRecord] {
        guard let collection else { return month.photos }
        let byID = Dictionary(uniqueKeysWithValues: model.allPhotos.map { ($0.id, $0) })
        return collection.ids.compactMap { byID[$0] }
    }
    private var scope: ReviewScope { collection.map { .collection(Set($0.ids)) } ?? .month(month.id) }
    private var canUndo: Bool { collection == nil ? state.canUndo : collectionHistory.contains { state.decisions[$0] != nil } }
    private var month: PhotoMonth { model.currentMonth(originalMonth) }
    @State private var requested: SortingSession.Decision?
    @State private var reviewing = false
    @State private var restarting = false


    private var state: SortingSession {
        guard collection != nil else { return model.session(for: month) }
        let ids = photos.map(\.id)
        return SortingSession(assetIDs: ids, decisions: model.collectionDecisions(Set(ids)))
    }

    var body: some View {
        let photos = self.photos
        let state = self.state
        let decisions = state.decisions
        let count = decisions.count
        return VStack(spacing: 6) {
            VStack(spacing: 4) {
            Text("\(count) of \(photos.count) sorted")
                .font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
                .accessibilityIdentifier("tidy.sort.progress")
            TidyProgress(fraction: Double(count) / Double(max(1, photos.count)), height: 6)
                .padding(.horizontal, 30)
            }
            .padding(.bottom, 3)
            if let id = state.currentAssetID, let photo = photos.first(where: { $0.id == id }) {
                SwipeDeck(label: "Current photo", identifier: "tidy.sort.photo", requested: $requested, disabled: model.sortingBlocked, onDecision: { await decide($0, id: id) }) {
                    PhotoThumbnail(id: id, service: model.service, large: true, fixture: model.fixture, fit: true, warm: true, modified: photo.modified, clearBackdrop: true).id(id)
                } overlay: {
                    EmptyView()
                } rear: {
                    if let next = photos.first(where: { $0.id != id && decisions[$0.id] == nil }) {
                        PhotoThumbnail(id: next.id, service: model.service, large: true, fixture: model.fixture, fit: true, warm: true, modified: next.modified, localOnly: true, clearBackdrop: true).id(next.id)
                    }
                }
                .id(id)
                Text(photo.date?.formatted(date: .abbreviated, time: .shortened) ?? "Date unavailable")
                    .font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
                    .accessibilityIdentifier("tidy.sort.date")
                controls(count: state.queuedAssetIDs.count)
            } else {
                Spacer()
                ScrollView {
                    VStack(spacing: 16) {
                        if photos.isEmpty {
                            AchievementCard(kind: .empty, title: "Nothing to sort")
                        } else if state.queuedAssetIDs.isEmpty {
                            AchievementCard(kind: .kept, title: "Everything stays", detail: "You can sort these photos again whenever you want.")
                        } else {
                            AchievementCard(kind: .success, title: "All sorted", detail: "Check your selection before deleting.")
                        }
                    }
                    .padding(.horizontal, 4)
                }
                Spacer()
                let canRestart = decisions.values.contains(.keep)
                if !state.queuedAssetIDs.isEmpty {
                    if canRestart {
                        GlassTextButton(title: "Sort again") { restarting = true }
                            .accessibilityIdentifier("tidy.sort.restart")
                            .disabled(model.sortingBlocked)
                    }
                    PrimaryAction(title: "Review \(state.queuedAssetIDs.count)") { reviewing = true }
                        .disabled(model.sortingBlocked)
                } else if canRestart {
                    PrimaryAction(title: "Sort again") { restarting = true }
                        .accessibilityIdentifier("tidy.sort.restart")
                        .disabled(model.sortingBlocked)
                    GlassTextButton(title: "Back to Library", action: onBack)
                } else {
                    PrimaryAction(title: "Back to Library") { onBack() }
                }
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 10)
        .safeAreaInset(edge: .top, spacing: 3) {
            HStack {
                GlassIconButton(glyph: "BackGlyph", label: "Back", action: onBack)
                    .accessibilityIdentifier("tidy.sort.back")
                    .disabled(requested != nil || model.savingSwipe)
                Spacer()
                Text(title).font(TidyFonts.ui(21, weight: 600)).accessibilityAddTraits(.isHeader)
                Spacer()
                GlassIconButton(glyph: "UndoGlyph", label: "Undo") { undo() }
                    .disabled(!canUndo || requested != nil || model.sortingBlocked).opacity(canUndo ? 1 : 0.4)
                    .accessibilityIdentifier("tidy.sort.undo")
            }
            .padding(.horizontal, 16).padding(.top, 4)
            .background(TidyTheme.canvas)
            .zIndex(1)
        }
        .foregroundStyle(TidyTheme.ink)
        .background(TidyTheme.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .alert(AppBrand.name, isPresented: Binding(get: { model.storageError && model.notice != nil && !reviewing }, set: { if !$0 { model.notice = nil } })) {
            Button("OK") { model.notice = nil }
        } message: { Text(model.notice ?? "") }
        .alert("Sort again?", isPresented: $restarting) {
            Button("Start new pass") {
                let ids = Set(self.photos.map(\.id))
                Task {
                    if await model.restartSorting(ids: ids) { collectionHistory.removeAll() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Previously kept photos can be sorted again. Items marked for deletion stay in Review.")
        }
        .onAppear { model.setSortingActive(true) }
        .onDisappear { model.setSortingActive(false) }
        .fullScreenCover(isPresented: $reviewing) {
            MediaReviewView(model: model, scope: scope, onBack: { reviewing = false }, onFinish: { reviewing = false })
        }

    }

    private func controls(count: Int) -> some View {
        SortDecisionControls(prefix: "tidy.sort", count: count,
                             onMark: { requested = .queuedForDeletion },
                             onReview: { reviewing = true },
                             onKeep: { requested = .keep },
                             disabled: model.sortingBlocked || requested != nil)
    }

    private func decide(_ decision: SortingSession.Decision, id: String) async -> Bool {
        let saved = await model.commitSwipe(decision, id: id, month: month, collection: collection != nil)
        if saved {
            if collection != nil { collectionHistory.append(id) }
            if TidyPreferences.hapticsEnabled { UISelectionFeedbackGenerator().selectionChanged() }
        }
        return saved
    }

    private func undo() {
        guard collection != nil else { model.undo(in: month); return }
        while let id = collectionHistory.popLast() {
            if state.decisions[id] != nil { model.undoInCollection([id]); return }
        }
    }
}
