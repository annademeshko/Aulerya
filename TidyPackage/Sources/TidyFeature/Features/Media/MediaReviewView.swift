import SwiftUI

struct MediaHeader: View {
    let title: String
    let identifier: String
    var disabled = false
    let onBack: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            GlassIconButton(glyph: "BackGlyph", label: "Back", action: onBack)
                .accessibilityIdentifier(identifier)
                .disabled(disabled)
            Text(title).font(TidyFonts.ui(21, weight: 600))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
        }
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 4)
        .background(TidyTheme.canvas)
    }
}

struct MediaTile: View {
    let record: PhotoRecord
    let model: LibraryModel
    var selected = false
    var keep = false
    var large = false
    var fit = false
    var body: some View {
        PhotoThumbnail(id: record.id, service: model.service, large: large, fixture: model.fixture, fit: fit)
            .clipShape(.rect(cornerRadius: large ? 20 : 13))
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white).frame(width: 23, height: 23)
                        .background(TidyTheme.primaryTint, in: .circle)
                        .padding(7)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if record.isVideo {
                    Text(record.durationLabel).font(TidyFonts.ui(12, weight: 600))
                        .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.black.opacity(0.75), in: .capsule).padding(7)
                } else if keep {
                    Text("Keep").font(TidyFonts.ui(13, weight: 600))
                        .foregroundStyle(TidyTheme.ink).padding(.horizontal, 13).padding(.vertical, 5)
                        .background(.regularMaterial, in: .capsule).padding(7)
                }
            }
            .contentShape(.rect(cornerRadius: large ? 20 : 13))
    }
}

struct MediaReviewView: View {
    let model: LibraryModel
    let scope: ReviewScope
    let onBack: () -> Void
    let onFinish: () -> Void
    @State private var lastError = false
    private var records: [PhotoRecord] { model.reviewRecords(scope) }
    private var clipCount: Int { records.filter(\.isVideo).count }
    private var photoCount: Int { records.count - clipCount }
    private var noun: String {
        if clipCount == 0 { return records.count == 1 ? "photo" : "photos" }
        if photoCount == 0 { return records.count == 1 ? "video" : "videos" }
        return "items"
    }
    private var detail: String {
        switch scope {
        case .exact: return "\(records.count) extra \(records.count == 1 ? "copy" : "copies")"
        case .similar, .matches: return "\(records.count) similar \(records.count == 1 ? "photo" : "photos")"
        case .mixed, .collection:
            return photoCount > 0 && clipCount > 0
                ? "\(photoCount) \(photoCount == 1 ? "photo" : "photos") · \(clipCount) \(clipCount == 1 ? "video" : "videos")"
                : ""
        case .month: return ""
        }
    }

    var body: some View {
        let records = self.records
        Group {
            if let receipt = model.receipt {
                VStack(spacing: 18) {
                    ScrollView {
                        SessionAchievement(photos: receipt.photos, videos: receipt.videos)
                            .padding(.vertical, 12)
                    }
                    Text("Deleted items move to Recently Deleted.").font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
                    PrimaryAction(title: "Keep going") { model.receipt = nil; onFinish() }
                        .accessibilityIdentifier("tidy.result.done")
                }
                .padding(20)
            } else if model.deleting {
                VStack(spacing: 20) {
                    Spacer()
                    AchievementCard(kind: .moving, title: "Moving to Recently Deleted…")
                    ProgressView()
                    Spacer()
                }
                .padding(20)
            } else {
                VStack(spacing: 0) {
                    MediaHeader(title: "Review", identifier: "tidy.review.back", disabled: model.deleting, onBack: onBack)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            VStack(spacing: 6) {
                                if !records.isEmpty {
                                    Text("\(records.count) \(noun) to delete").font(TidyFonts.display(30))
                                        .accessibilityAddTraits(.isHeader)
                                    if !detail.isEmpty { Text(detail).font(TidyFonts.ui(15, weight: 600)).foregroundStyle(TidyTheme.muted) }
                                    Text("Tap an item to remove it from this list.").font(TidyFonts.ui(15)).foregroundStyle(TidyTheme.muted)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                            if lastError {
                                AchievementCard(kind: .error, title: "Deletion not completed", detail: "Your selection is saved.")
                            }
                            if records.isEmpty {
                                AchievementCard(kind: .emptyReview, title: "Nothing to delete").padding(.top, 20)
                            } else {
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                                    ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                                        Button { model.removeFromReview(record.id, scope: scope) } label: {
                                            MediaTile(record: record, model: model, selected: true)
                                                .aspectRatio(113.0 / 109.0, contentMode: .fit)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Remove mark")
                                        .accessibilityValue("\(record.isVideo ? "Video" : "Photo") \(index + 1) of \(records.count), \(record.date?.formatted(date: .abbreviated, time: .shortened) ?? "Date unavailable")")
                                        .accessibilityHint("Removes the mark without deleting the item")
                                        .disabled(model.deleting || model.storageError)
                                    }
                                }
                                .padding(.top, 16)
                            }
                        }
                        .padding(.horizontal, 20).padding(.top, 20)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Items move to Recently Deleted and may sync to other devices via iCloud.")
                            .font(TidyFonts.ui(14)).foregroundStyle(TidyTheme.muted)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                        if model.interrupted {
                            Text("A previous deletion was interrupted. Check Photos before reviewing again.")
                                .font(TidyFonts.ui(13))
                            GlassTextButton(title: "Review current selection") { model.acknowledgeInterrupted() }.disabled(model.storageError)
                        }
                        if model.storageError { Text("Progress could not be saved. Deletion is disabled.").font(TidyFonts.ui(13)) }
                        PrimaryAction(title: model.deleting ? "Deleting…" : "Delete \(records.count) \(noun)", destructive: true) {
                            let reviewed = records
                            lastError = false
                            Task {
                                await model.deleteReviewed(reviewed, scope: scope)
                                lastError = model.notice != nil && model.receipt == nil
                            }
                        }
                        .disabled(model.deleting || model.fixture || model.storageError || model.interrupted || records.isEmpty)
                        .accessibilityIdentifier("tidy.review.delete")
                    }
                    .padding(.horizontal, 20).padding(.vertical, 14)
                }
            }
        }
        .foregroundStyle(TidyTheme.ink)
        .background(TidyTheme.canvas.ignoresSafeArea())
        .interactiveDismissDisabled(model.deleting)
        .alert(AppBrand.name, isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK") { model.notice = nil }
        } message: { Text(model.notice ?? "") }
    }
}
