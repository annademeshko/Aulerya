import SwiftUI

struct PermissionView: View {
    let access: PhotoAccess
    var busy: Bool
    var request: () -> Void
    var previewOnly = false
    var introRevealed = true
    var introHeaderVisible = true
    @Environment(\.openURL) private var openURL
    @State private var showingPrivacy = false
    private var hasPrivacyStep: Bool { previewOnly || access == .notDetermined }


    var body: some View {
        Group {
            if showingPrivacy && hasPrivacyStep {
                PrivacyIntroduction(onBack: { showingPrivacy = false })
            } else {
                tutorialPage
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PrimaryAction(title: hasPrivacyStep && !showingPrivacy ? "Continue" : previewOnly ? "Done" : access == .denied ? "Open Settings" : busy ? "Requesting…" : "Allow photo access") {
                if hasPrivacyStep && !showingPrivacy {
                    showingPrivacy = true
                } else if previewOnly {
                    request()
                } else if access == .denied {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } else {
                    request()
                }
            }
            .disabled(!previewOnly && (busy || access == .restricted || access == .unknown))
            .accessibilityIdentifier(hasPrivacyStep && !showingPrivacy ? "tidy.permission.continue" : "tidy.permission.allow")
            .brandEntrance(introRevealed, delay: 0.60, travel: 12)
            .padding(.horizontal, 20).padding(.bottom, 18)
            .background(TidyTheme.canvas)
        }
    }

    private var tutorialPage: some View {
        ScrollView {
            VStack(spacing: 18) {
                BrandHeaderWordmark(visible: introHeaderVisible)
                    .padding(.top, 16)
                ZStack {
                    Color.clear.frame(height: 252)
                    if introRevealed {
                        SwipeTutorialDemo()
                            .transition(.identity)
                    }
                }
                .padding(.top, 2)
                .brandEntrance(introRevealed, delay: 0.46, travel: 16, initialScale: 0.96)
                Text("Make room for\nwhat matters.")
                    .font(TidyFonts.display(34))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .brandEntrance(introRevealed, delay: 0.52)
                tutorialSteps
                    .brandEntrance(introRevealed, delay: 0.56)
                if !previewOnly && (access == .restricted || access == .unknown || access == .denied) {
                    AchievementCard(kind: .permission,
                                    title: "Photo access",
                                    detail: access == .denied ? "Photo access is off. You can enable it in Settings." : "Photo access is unavailable on this device.")
                    .brandEntrance(introRevealed, delay: 0.56)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .foregroundStyle(TidyTheme.ink)
        }
        .scrollClipDisabled()
    }

    private var tutorialSteps: some View {
        VStack(spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    directionHint("Swipe left", detail: "Mark to delete", keeping: false)
                    directionHint("Swipe right", detail: "Keep it", keeping: true)
                }
                VStack(spacing: 8) {
                    directionHint("Swipe left", detail: "Mark to delete", keeping: false)
                    directionHint("Swipe right", detail: "Keep it", keeping: true)
                }
            }
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(TidyTheme.accentInk)
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Changed your mind?").font(TidyFonts.ui(15, weight: 600))
                    Text("Undo a swipe or unmark items in Review.")
                        .font(TidyFonts.ui(14))
                        .foregroundStyle(TidyTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .libraryCardSurface()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("tidy.tutorial.review")
        }
    }

    private func directionHint(_ title: String, detail: String, keeping: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: keeping ? "arrow.right" : "arrow.left")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(keeping ? TidyTheme.accentInk : TidyTheme.destructiveInk)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(TidyFonts.ui(15, weight: 600))
                Text(detail).font(TidyFonts.ui(13)).foregroundStyle(TidyTheme.muted)
            }
            .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .libraryCardSurface()
        .accessibilityElement(children: .combine)
    }
}

// Trust information precedes the real iOS permission request. No data
// collection, sign-up, or permission mutation is performed by this screen.
private struct PrivacyIntroduction: View {
    let onBack: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    GlassIconButton(glyph: "BackGlyph", label: "Back", action: onBack)
                        .accessibilityIdentifier("tidy.privacy.back")
                    Spacer()
                    Text(AppBrand.wordmark)
                        .foregroundStyle(AppBrand.color)
                        .font(TidyFonts.display(27))
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .accessibilityHidden(true)
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                }
                VStack(spacing: 12) {
                    Image(AchievementKind.permission.art, bundle: .module)
                        .resizable().scaledToFit()
                        .frame(width: 148, height: 148)
                        .accessibilityHidden(true)
                    Text("Your photos.\nYour rules.")
                        .font(TidyFonts.display(36))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("tidy.privacy.title")
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .background(AchievementKind.permission.surface, in: .rect(cornerRadius: 28))
                VStack(spacing: 8) {
                    promise("On your device", detail: "Photos and videos are processed locally, never uploaded to Aulerya.", symbol: "iphone", tint: TidyTheme.storagePhotos, identifier: "local")
                    promise("No account needed", detail: "No sign-up or account connection required.", symbol: "person.crop.circle.badge.checkmark", tint: TidyTheme.storageVideos, identifier: "account")
                    promise("Always your choice", detail: "Review your selection and confirm in iOS before anything is deleted.", symbol: "checkmark.shield", tint: TidyTheme.storageAvailable, identifier: "control")
                }
                Text("Your existing iCloud Photos settings still apply.")
                    .font(TidyFonts.ui(13))
                    .foregroundStyle(TidyTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .foregroundStyle(TidyTheme.ink)
    }

    private func promise(_ title: String, detail: String, symbol: String, tint: Color, identifier: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(TidyTheme.accentInk)
                .frame(width: 48, height: 48)
                .background(tint, in: .rect(cornerRadius: 15))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(TidyFonts.ui(18, weight: 700))
                Text(detail)
                    .font(TidyFonts.ui(15))
                    .foregroundStyle(TidyTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .libraryCardSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tidy.privacy.\(identifier)")
    }
}

// Self-contained demo with bundled sample photos only. It never requests
// PhotoKit permission, changes sorting state, or touches the real library.
struct SwipeTutorialDemo: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var started = Date()
    @State private var pausedAt: Date?
    @State private var completed = false

    private let samples = ["OnboardingBeach", "OnboardingDog", "OnboardingLandscape"]
    private let cycleDuration: TimeInterval = 1.65
    private let flightEnd: TimeInterval = 1.42
    private var duration: TimeInterval { cycleDuration * Double(samples.count - 1) + flightEnd }

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: completed || reduceMotion || scenePhase != .active)) { context in
                let end = duration + TutorialAchievementMotion.duration
                let elapsed = min(end, max(0, (pausedAt ?? context.date).timeIntervalSince(started)))
                let done = completed || reduceMotion || elapsed >= duration
                let finished = completed || elapsed >= end
                ZStack {
                    if done {
                        TutorialAchievement(revealElapsed: completed || reduceMotion ? TutorialAchievementMotion.duration : elapsed - duration)
                            .frame(maxWidth: 360)
                    } else {
                        deck(elapsed: elapsed, availableWidth: proxy.size.width)
                            .accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: finished) { _, value in
                    if value && !reduceMotion { completed = true }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Swipe left to mark for deletion. Swipe right to keep.")
                .accessibilityValue(finished || reduceMotion ? "Nice work! Three sample photos sorted." : "Demonstrating sorting")
                .accessibilityIdentifier("tidy.permission.demo")
            }
        }
        .frame(height: 252)
        // Mask individual image corners, not the animated deck.
        .allowsHitTesting(false)
        .onAppear {
            started = Date()
            pausedAt = scenePhase == .active ? nil : Date()
            completed = false
        }
        .onChange(of: scenePhase) { _, value in
            if value != .active {
                if pausedAt == nil { pausedAt = Date() }
            } else if let pausedAt {
                started = started.addingTimeInterval(Date().timeIntervalSince(pausedAt))
                self.pausedAt = nil
            }
        }
    }

    private func deck(elapsed: TimeInterval, availableWidth: CGFloat) -> some View {
        let step = min(samples.count - 1, Int(elapsed / cycleDuration))
        let phase = elapsed - Double(step) * cycleDuration
        let keeping = step != 1
        let direction: CGFloat = keeping ? 1 : -1
        let drag = ease((phase - 0.28) / 0.54)
        let release = ease((phase - 0.82) / 0.60)
        let promotion = ease((phase - 0.66) / 0.76)
        let travel = direction * (64 * drag + (availableWidth + 140) * release)
        let width = min(170, availableWidth * 0.46)
        let height = width * 1.35

        return ZStack {
            // Render only the remaining cards. A sorted photo never re-enters.
            if step + 2 < samples.count {
                memory(samples[step + 2], width: width, height: height)
                    .scaleEffect(0.90 + 0.05 * promotion)
                    .rotationEffect(.degrees(-13 + 23 * promotion))
                    .offset(x: -46 + 92 * promotion, y: 12 - 6 * promotion)
            }
            if step + 1 < samples.count {
                memory(samples[step + 1], width: width, height: height)
                    .scaleEffect(0.95 + 0.05 * promotion)
                    .rotationEffect(.degrees(10 - 17 * promotion))
                    .offset(x: 46 * (1 - promotion), y: 6 * (1 - promotion))
            }
            ZStack(alignment: keeping ? .topLeading : .topTrailing) {
                memory(samples[step], width: width, height: height)
                stamp(keeping ? "Keep" : "Let go", keeping: keeping)
                    .rotationEffect(.degrees(keeping ? -7 : 7))
                    .padding(8)
                    .opacity(min(1, drag * 3))
            }
            .rotationEffect(.degrees(-7 + Double(direction) * (18 * drag + 12 * release)), anchor: .bottom)
            .offset(x: travel, y: 16 * release)
            .opacity(phase >= flightEnd ? 0 : 1)
        }
    }

    private func ease(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    private func stamp(_ title: String, keeping: Bool) -> some View {
        Label(title, systemImage: keeping ? "checkmark" : "trash")
            .font(TidyFonts.ui(15, weight: 600))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(keeping ? TidyTheme.primaryTint : TidyTheme.destructiveTint, in: .capsule)
            .shadow(color: .black.opacity(0.16), radius: 7, y: 3)
    }

    private func memory(_ name: String, width: CGFloat, height: CGFloat) -> some View {
        Image(name, bundle: .module).resizable().scaledToFill()
            .frame(width: width, height: height)
            .clipped()
            .clipShape(.rect(cornerRadius: 15))
            .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
    }
}
