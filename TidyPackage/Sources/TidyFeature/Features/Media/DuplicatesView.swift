import SwiftUI

struct SimilarView: View {
    let model: LibraryModel
    let onBack: () -> Void
    @State private var comparing: DuplicateGroup?
    @State private var reviewing = false
    @State private var exitAfterReview = false
    @State private var cloudConfirmation = false

    private let scope: ReviewScope = .matches
    private var groups: [DuplicateGroup] { model.matchGroups }

    var body: some View {
        Group {
            if let group = comparing {
                DuplicateCompareView(group: group, model: model, onBack: { comparing = nil }, onApply: { ids in
                    if model.applyMatchSelection(ids, to: group) { comparing = nil }
                })
            } else {
                VStack(spacing: 0) {
                    MediaHeader(title: "Similar", identifier: "tidy.duplicates.back", onBack: onBack)
                    switch model.scanPhase {
                    case .idle, .scanning:
                        Spacer(minLength: 12)
                        VStack(spacing: 6) {
                            AchievementCard(kind: .loading, title: "Finding similar photos…")
                            VStack(spacing: 6) {
                                if model.scanTotal > 0 {
                                    TidyProgress(fraction: Double(model.scanChecked) / Double(model.scanTotal), height: 6)
                                    Text("\(model.scanChecked) of \(model.scanTotal) photos checked")
                                        .font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
                                } else {
                                    ProgressView().tint(TidyTheme.accentInk)
                                }
                            }
                            .accessibilityIdentifier("tidy.similar.scan.progress")
                            .padding(.horizontal, 12)
                        }
                        .padding(.horizontal, 20)
                        Spacer(minLength: 12)
                        Text("You can go back while the scan continues.")
                            .font(TidyFonts.ui(14)).foregroundStyle(TidyTheme.muted)
                            .padding(.horizontal, 20).padding(.bottom, 8)
                        PrimaryAction(title: "Stop scan") { model.stopScan() }
                            .accessibilityIdentifier("tidy.similar.stop")
                            .padding(.horizontal, 20).padding(.bottom, 20)
                    case .interrupted:
                        Spacer()
                        AchievementCard(kind: model.scanStoppedByUser ? .empty : .error,
                                        title: model.scanStoppedByUser ? "Scan stopped" : "Couldn’t finish the scan",
                                        detail: "Your photos haven’t changed.").padding(.horizontal, 20)
                        Spacer()
                        PrimaryAction(title: model.scanStoppedByUser ? "Start scan" : "Try again") { model.startScan() }.padding(20)
                    case .ready:
                        results
                    }
                }
            }
        }
        .foregroundStyle(TidyTheme.ink)
        .background(TidyTheme.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { if model.scanPhase == .idle { model.startScan() } }
        .confirmationDialog("Scan iCloud photos?", isPresented: $cloudConfirmation, titleVisibility: .visible) {
            Button("Scan with iCloud") { model.startScan(network: true) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("PhotoKit may download photos from iCloud. This can use data and take longer. Analysis stays on your device.") }
        .fullScreenCover(isPresented: $reviewing, onDismiss: {
            if exitAfterReview { exitAfterReview = false; onBack() }
        }) {
            MediaReviewView(model: model, scope: scope, onBack: { reviewing = false }, onFinish: { exitAfterReview = true; reviewing = false })
        }
    }

    private var results: some View {
        let selection = model.matchSelectionIDs
        return VStack(spacing: 6) {
            HStack(spacing: 10) {
                let total = Set(groups.flatMap { $0.photos.map(\.id) }).count
                Text("\(groups.count) groups · \(total) photos")
                    .font(TidyFonts.ui(21, weight: 700))
                    .accessibilityIdentifier("tidy.similar.summary")
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                Menu {
                    Button("Scan again") { model.startScan() }
                    if model.scanResult.skipped > 0 {
                        Button("Include iCloud photos") { cloudConfirmation = true }
                    }
                    Text("Live Photos and bursts are excluded.")
                    if model.access == .limited { Text("Only selected photos are included.") }
                    if model.scanResult.skipped > 0 { Text("\(model.scanResult.skipped) photos could not be fully checked.") }
                    if model.scanResult.comparisonLimited > 0 { Text("Some groups were partly compared.") }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .accessibilityLabel("Scan options")
            }
            .padding(.horizontal, 20)
            if model.scanResult.skipped > 0 || model.scanResult.comparisonLimited > 0 || model.access == .limited {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                    Text(model.scanResult.skipped > 0 ? "\(model.scanResult.skipped) photos not fully checked" : model.access == .limited ? "Limited photo access" : "Some groups partly checked")
                    Spacer(minLength: 0)
                    if model.scanResult.skipped > 0 {
                        Button("Check iCloud") { cloudConfirmation = true }
                            .font(TidyFonts.ui(14, weight: 600))
                            .frame(minHeight: 44)
                    }
                }
                .font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
                .padding(.horizontal, 20)
            }
            if groups.isEmpty {
                Spacer()
                AchievementCard(kind: .empty,
                    title: model.scanResult.skipped == 0 && model.scanResult.comparisonLimited == 0 ? "No matches found" : "No matches in checked photos")
                    .padding(.horizontal, 20)
                Spacer()
                GlassTextButton(title: "Scan again") { model.startScan() }.padding(.bottom, 8)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(groups) { group in
                            Button { comparing = group } label: { groupCard(group, selection: selection.intersection(group.photos.map(\.id))) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("tidy.duplicates.group")
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 4)
                }
            }
            let count = selection.count
            PrimaryAction(title: count > 0 ? "Review \(count) \(count == 1 ? "photo" : "photos")" : "Back to library") {
                if count > 0 { reviewing = true }
                else { onBack() }
            }
            .accessibilityIdentifier("tidy.duplicates.review")
            .padding(.horizontal, 20).padding(.bottom, 14)
        }
    }

    private func groupCard(_ group: DuplicateGroup, selection: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(group.photos.count) \(group.exact ? "identical" : "similar") photos").font(TidyFonts.ui(18, weight: 600))
                Spacer()
                TidyGlyph(name: "ChevronRight", size: 16).foregroundStyle(TidyTheme.disclosureInk)
            }
            Text((group.photos.first?.date?.formatted(date: .abbreviated, time: .omitted) ?? "Date unavailable") + (group.exact ? " · Identical files" : " · Possible match"))
                .font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
            HStack(spacing: 10) {
                ForEach(Array(group.photos.prefix(2))) { record in
                    MediaTile(record: record, model: model, selected: selection.contains(record.id), keep: group.exact && !selection.contains(record.id))
                        .aspectRatio(1.28, contentMode: .fit)
                }
            }
            HStack {
                Spacer()
                Text(selection.isEmpty ? "No photos selected" : "\(selection.count) selected").font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
            }
        }
        .padding(13)
        .foregroundStyle(TidyTheme.ink)
        .background(TidyTheme.card, in: .rect(cornerRadius: 23))
        .contentShape(.rect(cornerRadius: 23))
    }
}

private struct DuplicateCompareView: View {
    let group: DuplicateGroup
    let model: LibraryModel
    let onBack: () -> Void
    let onApply: (Set<String>) -> Void
    @State private var selection: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            MediaHeader(title: "Compare", identifier: "tidy.compare.back", onBack: onBack)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(group.exact ? "Keep one copy" : "Choose what to remove").font(TidyFonts.display(30))
                    Text(group.exact ? "Choose which photo you want to keep." : "Tap photos you no longer want to keep.")
                        .font(TidyFonts.ui(15)).foregroundStyle(TidyTheme.muted)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 11), count: 2), spacing: 15) {
                        ForEach(group.photos) { record in
                            Button {
                                if group.exact {
                                    selection = group.safeSelection(Set(group.photos.filter { $0.id != record.id }.map(\.id)))
                                } else {
                                    if selection.contains(record.id) { selection.remove(record.id) }
                                    else { selection = group.safeSelection(selection.union([record.id])) }
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    MediaTile(record: record, model: model, selected: selection.contains(record.id), keep: group.exact && !selection.contains(record.id), large: true, fit: true)
                                        .aspectRatio(0.83, contentMode: .fit)
                                    Text(record.date?.formatted(date: .abbreviated, time: .omitted) ?? "Date unavailable")
                                        .font(TidyFonts.ui(15, weight: 600))
                                    Text(group.exact ? "\(record.width) × \(record.height)" : (record.date?.formatted(date: .omitted, time: .shortened) ?? ""))
                                        .font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(group.exact ? "Keep this copy" : "Select similar photo")
                            .accessibilityAddTraits(selection.contains(record.id) ? .isSelected : [])
                            .accessibilityIdentifier("tidy.compare.photo")
                        }
                    }
                    .padding(.top, 14)
                }
                .padding(20)
            }
            Text("At least one photo stays in each group. Nothing is deleted until you confirm in Review.")
                .font(TidyFonts.ui(15)).foregroundStyle(TidyTheme.muted).multilineTextAlignment(.center).padding(20)
            if model.scanPhase != .ready {
                Text("Library changed. Go back and scan again.").font(TidyFonts.ui(14)).foregroundStyle(TidyTheme.destructiveInk)
            } else if model.storageError {
                Text("Could not save your selection. No photos were deleted.").font(TidyFonts.ui(14)).foregroundStyle(TidyTheme.destructiveInk)
            }
            PrimaryAction(title: "Save selection") { onApply(selection) }
                .disabled(model.scanPhase != .ready || model.storageError || model.interrupted || model.deleting)
                .accessibilityIdentifier("tidy.compare.apply")
                .padding(.horizontal, 20).padding(.bottom, 14)
        }
        .onAppear { selection = model.matchSelection(for: group) }
    }
}
