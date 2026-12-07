import SwiftUI

// A drag tracks the finger without interpolation. Release either springs back
// or carries the card beyond the viewport before recording the local decision.
enum SwipeRelease {
    static func decision(horizontal: CGFloat, vertical: CGFloat, predicted: CGFloat, width: CGFloat) -> SortingSession.Decision? {
        guard abs(horizontal) > abs(vertical), abs(horizontal) >= 24 else { return nil }
        let threshold = max(72, width * 0.26)
        let projected = abs(horizontal) >= threshold || (abs(horizontal) >= 38 && abs(predicted) >= width * 0.52 && horizontal * predicted > 0)
        guard projected else { return nil }
        return horizontal > 0 ? .keep : .queuedForDeletion
    }
}

struct SwipeDeck<Front: View, Overlay: View, Rear: View>: View {
    let label: String
    let identifier: String
    @Binding var requested: SortingSession.Decision?
    var disabled = false
    let onDecision: @MainActor (SortingSession.Decision) async -> Bool
    @ViewBuilder let front: () -> Front
    @ViewBuilder let overlay: () -> Overlay
    @ViewBuilder let rear: () -> Rear
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var touching = false
    @State private var translation: CGSize = .zero
    @State private var flying = false

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let height = max(1, proxy.size.height)
            let reveal = min(1, abs(translation.width) / max(1, width * 0.55))
            ZStack {
                rear()
                    .frame(width: width, height: height)
                    .clipShape(.rect(cornerRadius: 25))
                    .scaleEffect(reduceMotion ? 1 : 0.94 + 0.06 * reveal)
                    .rotationEffect(.degrees(reduceMotion ? 0 : 2 * (1 - reveal)))
                    .offset(y: reduceMotion ? 0 : -5 * (1 - reveal))
                    .opacity(min(1, reveal * 8))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                ZStack {
                    front()
                        .frame(width: width, height: height)
                        .contentShape(.rect(cornerRadius: 25))
                        .gesture(DragGesture(minimumDistance: 12, coordinateSpace: .global)
                            .updating($touching) { _, state, _ in state = true }
                            .onChanged { value in
                                guard !disabled, requested == nil, !flying else { return }
                                guard abs(value.translation.width) > abs(value.translation.height) || translation != .zero else { return }
                                translation = CGSize(width: value.translation.width, height: value.translation.height * 0.24)
                            }
                            .onEnded { value in
                                guard !disabled, requested == nil, !flying else { return }
                                if let choice = SwipeRelease.decision(horizontal: value.translation.width, vertical: value.translation.height,
                                                                     predicted: value.predictedEndTranslation.width, width: width) {
                                    requested = choice
                                } else { restore() }
                            })
                    overlay()
                    if abs(translation.width) > 24 {
                        SwipeFeedbackBadge(keeping: translation.width > 0)
                            .opacity(min(1, (abs(translation.width) - 24) / 42))
                            .frame(maxWidth: .infinity, maxHeight: .infinity,
                                   alignment: translation.width > 0 ? .topLeading : .topTrailing)
                            .padding(22)
                    }
                }
                .frame(width: width, height: height)
                .clipShape(.rect(cornerRadius: 25))
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(max(-26, min(26, translation.width / width * 25)))), anchor: .bottom)
                .offset(x: reduceMotion ? 0 : translation.width, y: reduceMotion ? 0 : translation.height)
                .opacity(reduceMotion && flying ? 0 : 1)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
                .accessibilityAction(named: Text("Keep")) { if !disabled && !flying && requested == nil { requested = .keep } }
                .accessibilityAction(named: Text("Mark for deletion")) { if !disabled && !flying && requested == nil { requested = .queuedForDeletion } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Do not clip the deck's viewport: the outgoing card can extend past the layout bounds during rotation.
            .onChange(of: requested) { _, choice in
                guard let choice, !flying else { return }
                flying = true
                let direction: CGFloat = choice == .keep ? 1 : -1
                withAnimation(.easeOut(duration: reduceMotion ? 0.12 : 0.24), completionCriteria: .logicallyComplete) {
                    translation = CGSize(width: direction * (proxy.size.width + width), height: translation.height + 24)
                } completion: {
                    guard flying, requested == choice else { return }
                    Task { @MainActor in
                        let committed = await onDecision(choice)
                        guard flying, requested == choice else { return }
                        if !committed {
                            restore()
                            flying = false
                            requested = nil
                            return
                        }
                        var transaction = Transaction(animation: nil)
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            translation = .zero
                            flying = false
                            requested = nil
                        }
                    }
                }
            }
            .onChange(of: touching) { _, active in
                if !active && requested == nil && !flying { restore() }
            }
            .onDisappear {
                // Leaving or losing access must not commit a delayed gesture.
                flying = false
                requested = nil
            }
        }
        .allowsHitTesting(!flying)
    }

    private func restore() {
        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.38, dampingFraction: 0.76)) {
            translation = .zero
        }
    }
}

struct SortDecisionControls: View {
    let prefix: String
    let count: Int
    let onMark: () -> Void
    let onReview: () -> Void
    let onKeep: () -> Void
    var disabled = false
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        Group {
            if dynamicType >= .accessibility2 {
                VStack(spacing: 8) {
                    HStack(alignment: .top, spacing: 16) {
                        Spacer(minLength: 0)
                        markControl
                        Spacer(minLength: 0)
                        keepControl
                        Spacer(minLength: 0)
                    }
                    reviewControl
                }
            } else {
                HStack(alignment: .top, spacing: 8) {
                    markControl
                    Spacer(minLength: 0)
                    reviewControl.frame(height: 64)
                    Spacer(minLength: 0)
                    keepControl
                }
                .frame(maxWidth: 305)
            }
        }
        .padding(.top, 6)
        .disabled(disabled)
    }

    private var markControl: some View {
        decision(glyph: "TrashGlyph", title: "Delete", label: "Mark for deletion", destructive: true, action: onMark)
    }

    private var keepControl: some View {
        decision(glyph: "KeepGlyph", title: "Keep", label: "Keep", destructive: false, action: onKeep)
    }

    private var reviewControl: some View {
        GlassTextButton(title: "Review \(count)", minWidth: 115, action: onReview)
            .accessibilityIdentifier("\(prefix).review")
    }

    private func decision(glyph: String, title: String, label: String, destructive: Bool, action: @escaping () -> Void) -> some View {
        VStack(spacing: 7) {
            GlassIconButton(glyph: glyph, label: label, size: 64, prominent: !destructive, destructive: destructive, action: action)
                .accessibilityIdentifier("\(prefix).\(destructive ? "mark" : "keep")")
            Text(title).font(TidyFonts.ui(13, weight: 500)).foregroundStyle(TidyTheme.muted)
                .accessibilityHidden(true)
        }
        .frame(minWidth: 76)
    }
}
