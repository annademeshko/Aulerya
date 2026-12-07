import SwiftUI

// Only the decorative illustration is exported from Figma. Text, metrics,
// semantic colors, and layout remain native, accessible SwiftUI views.
enum AchievementKind {
    case success, kept, empty, loading, error, permission, moving, emptyReview
    var art: String {
        switch self {
        case .success: "AchievementSuccess"
        case .kept: "AchievementKept"
        case .empty: "AchievementEmpty"
        case .loading: "AchievementLoading"
        case .error: "AchievementError"
        case .permission: "AchievementPermission"
        case .moving: "AchievementMoving"
        case .emptyReview: "AchievementEmptyReview"
        }
    }
    var surface: Color {
        switch self {
        case .success: TidyTheme.semanticSurface(0xF9E4EF)
        case .kept: TidyTheme.semanticSurface(0xECF4D6)
        case .empty, .emptyReview: TidyTheme.semanticSurface(0xEAE7FA)
        case .loading: TidyTheme.semanticSurface(0xE4F1FB)
        case .error: TidyTheme.semanticSurface(0xFBE7E3)
        case .permission: TidyTheme.semanticSurface(0xEEE7FA)
        case .moving: TidyTheme.semanticSurface(0xFBE9DD)
        }
    }
}

// One semantic headline and optional complementary detail. Never add a
// generic status badge that repeats the headline or the surrounding action.
struct AchievementCard: View {
    let kind: AchievementKind
    let title: String
    var detail: String? = nil
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        let layout = dynamicType.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(TidyFonts.display(25))
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(TidyFonts.ui(17))
                        .foregroundStyle(TidyTheme.semanticMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            Image(kind.art, bundle: .module)
                .resizable().scaledToFit()
                .frame(width: 132, height: 132)
                .frame(maxWidth: dynamicType.isAccessibilitySize ? .infinity : nil)
                .accessibilityHidden(true)
        }
        .foregroundStyle(TidyTheme.semanticInk)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(kind.surface, in: .rect(cornerRadius: 28))
        .accessibilityIdentifier("tidy.achievement.\(kind.art)")
    }
}

// A single receipt line; mixed media preserves the breakdown without a repeated total.
struct DeletionAchievementCopy {
    static func summary(photos: Int, videos: Int) -> String {
        if videos == 0 { return "\(photos) \(photos == 1 ? "photo" : "photos") deleted" }
        if photos == 0 { return "\(videos) \(videos == 1 ? "video" : "videos") deleted" }
        return "\(photos) \(photos == 1 ? "photo" : "photos") and \(videos) \(videos == 1 ? "video" : "videos") deleted"
    }
}

struct SessionAchievement: View {
    let photos: Int
    let videos: Int

    var body: some View {
        VStack(spacing: 12) {
            Image(AchievementKind.success.art, bundle: .module)
                .resizable().scaledToFit().frame(width: 172, height: 172)
                .accessibilityHidden(true)
            Text("Nice work!").font(TidyFonts.display(34))
                .accessibilityAddTraits(.isHeader)
            Text(DeletionAchievementCopy.summary(photos: photos, videos: videos))
                .font(TidyFonts.ui(22, weight: 600))
                .foregroundStyle(TidyTheme.semanticInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tidy.achievement.result.summary")
        }
        .foregroundStyle(TidyTheme.semanticInk)
        .padding(.vertical, 32).padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .background(TidyTheme.semanticSurface(0xF9E4EF), in: .rect(cornerRadius: 28))
    }
}

// Compact educational result, never a receipt for actual deletion.
struct TutorialAchievement: View {
    var revealElapsed: TimeInterval = TutorialAchievementMotion.duration

    var body: some View {
        let motion = TutorialAchievementMotion(elapsed: revealElapsed)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nice work!")
                        .font(TidyFonts.display(27))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Practice complete")
                        .font(TidyFonts.ui(14))
                        .foregroundStyle(TidyTheme.semanticMuted)
                }
                Spacer(minLength: 0)
                Image(AchievementKind.success.art, bundle: .module)
                    .resizable().scaledToFit()
                    .frame(width: 112, height: 112)
                    .scaleEffect(motion.stickerScale)
                    .rotationEffect(.degrees(motion.stickerRotation))
                    .offset(y: motion.stickerOffset)
                    .opacity(motion.stickerOpacity)
                    .accessibilityHidden(true)
            }
            Text("2 kept · 1 marked")
                .font(TidyFonts.ui(14, weight: 600))
                .frame(maxWidth: .infinity)
                .padding(10)
                .background(TidyTheme.semanticBadge, in: .capsule)
                .opacity(motion.resultOpacity)
                .offset(y: motion.resultOffset)
        }
        .foregroundStyle(TidyTheme.semanticInk)
        .padding(18)
        .frame(minHeight: 208)
        .background(AchievementKind.success.surface, in: .rect(cornerRadius: 22))
        .offset(y: motion.cardOffset)
        .opacity(motion.cardOpacity)
    }
}


// A finite, deterministic reveal driven by the existing paused tutorial clock.
struct TutorialAchievementMotion: Sendable {
    static let duration: TimeInterval = 0.46
    let elapsed: TimeInterval

    private func ease(_ start: Double, _ end: Double) -> Double {
        let t = min(1, max(0, (elapsed - start) / (end - start)))
        return 1 - pow(1 - t, 3)
    }

    var cardOpacity: Double { ease(0, 0.20) }
    var cardOffset: CGFloat { CGFloat(8 * (1 - ease(0, 0.26))) }
    var stickerOpacity: Double { ease(0.06, 0.23) }
    var stickerScale: CGFloat {
        let enter = ease(0.06, 0.28)
        let settle = ease(0.28, 0.46)
        return CGFloat(0.82 + 0.22 * enter - 0.04 * settle)
    }
    var stickerRotation: Double { -7 * (1 - ease(0.06, 0.35)) }
    var stickerOffset: CGFloat { CGFloat(10 * (1 - ease(0.06, 0.35))) }
    var resultOpacity: Double { ease(0.16, 0.36) }
    var resultOffset: CGFloat { CGFloat(5 * (1 - ease(0.16, 0.40))) }
}
