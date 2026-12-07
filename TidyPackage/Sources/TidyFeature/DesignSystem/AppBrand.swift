import SwiftUI
import CoreText

// User-facing identity only. Existing persistence and bundle identifiers
// deliberately remain stable across a brand change.
enum AppBrand {
    static let name = "Aulerya"
    static let wordmark = "aulerya."
    static let color = TidyTheme.primaryTint
}

// Finite, deterministic choreography. All glyphs approach from the right;
// the dot arrives separately and settles with a short, restrained pop.
struct BrandIntroMotion {
    static let letterCount = 7
    static let stagger: TimeInterval = 0.125
    static let letterDuration: TimeInterval = 0.50
    static let dotStart: TimeInterval = 1.30
    static let dotDuration: TimeInterval = 0.32
    static let duration: TimeInterval = 1.72

    let elapsed: TimeInterval

    func progress(for index: Int) -> Double {
        let start = index == Self.letterCount ? Self.dotStart : Double(index) * Self.stagger
        let span = index == Self.letterCount ? Self.dotDuration : Self.letterDuration
        return min(1, max(0, (elapsed - start) / span))
    }

    func remainingTravel(for index: Int) -> Double {
        let t = progress(for: index)
        // Ease out into the final glyph position, with no accumulated drift.
        return (1 - t) * (1 - t) * (1 + 0.9 * t)
    }

    var dotLift: Double { -sin(.pi * progress(for: Self.letterCount)) * 5 }

    var dotScale: Double {
        let t = progress(for: Self.letterCount)
        if t < 0.72 { return 0.74 + 0.38 * (1 - pow(1 - t / 0.72, 2)) }
        let settle = (t - 0.72) / 0.28
        return 1.12 - 0.12 * settle
    }
}

// Shape the entire word once, rather than laying out separate Text views.
// Core Text preserves the actual Archivo 800 kerning and shared baseline.
@MainActor
private enum BrandWordmarkGeometry {
    static let size = CGSize(width: 272, height: 88)
    static let paths: [Path] = {
        let font = CTFontCreateWithName(TidyFonts.postScriptName(family: "Archivo", weight: 800) as CFString, 64, nil)
        let text = NSAttributedString(string: AppBrand.wordmark, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(text)
        let bounds = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
        let scale = min(256 / bounds.width, 72 / bounds.height)
        let x = (size.width - bounds.width * scale) / 2 - bounds.minX * scale
        let y = (size.height + bounds.height * scale) / 2 + bounds.minY * scale
        var paths: [Path] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = Array(repeating: CGGlyph(), count: count)
            var positions = Array(repeating: CGPoint.zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                guard let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
                let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: -scale,
                                                  tx: x + position.x * scale, ty: y - position.y * scale)
                paths.append(Path(outline).applying(transform))
            }
        }
        return paths
    }()
    static let inkBounds = paths.reduce(CGRect.null) { $0.union($1.boundingRect) }

    static func launchScale(width: CGFloat) -> CGFloat {
        min(1, max(0, width - 48) / size.width)
    }

    static func headerScale(in size: CGSize) -> CGFloat {
        min(max(0, size.width - 2) / inkBounds.width, size.height / inkBounds.height)
    }
}

// Measure the real header, including Dynamic Type and device safe areas.
struct BrandHeaderFrameKey: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        if let next = nextValue() { value = next }
    }
}

struct BrandHeaderWordmark: View {
    let visible: Bool

    var body: some View {
        let paths = BrandWordmarkGeometry.paths
        let bounds = BrandWordmarkGeometry.inkBounds
        Text(AppBrand.wordmark)
            .font(TidyFonts.display(49))
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .foregroundStyle(.clear)
            .overlay {
                Canvas { context, size in
                    let scale = BrandWordmarkGeometry.headerScale(in: size)
                    let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                        tx: size.width / 2 - bounds.midX * scale,
                        ty: size.height / 2 - bounds.midY * scale)
                    for path in paths {
                        context.fill(path.applying(transform), with: .color(AppBrand.color))
                    }
                }
                .opacity(visible ? 1 : 0)
                .accessibilityHidden(true)
            }
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: BrandHeaderFrameKey.self, value: proxy.frame(in: .global))
                }
            }
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("tidy.permission.title")
    }
}


struct BrandLaunchView: View {
    var speed: Double = 1
    var onFinished: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var started: Date?
    @State private var pausedAt: Date?
    @State private var completed = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: completed || reduceMotion || phase != .active)) { timeline in
            let elapsed = reduceMotion || completed ? BrandIntroMotion.duration :
                max(0, started.map { (pausedAt ?? timeline.date).timeIntervalSince($0) * speed } ?? 0)
            let finished = elapsed >= BrandIntroMotion.duration
            let paths = BrandWordmarkGeometry.paths
            Canvas { context, size in
                let motion = BrandIntroMotion(elapsed: elapsed)
                let ratio = BrandWordmarkGeometry.launchScale(width: size.width)
                let origin = CGPoint(x: (size.width - BrandWordmarkGeometry.size.width * ratio) / 2,
                                     y: (size.height - BrandWordmarkGeometry.size.height * ratio) / 2)
                let layout = CGAffineTransform(a: ratio, b: 0, c: 0, d: ratio, tx: origin.x, ty: origin.y)
                for (index, glyph) in paths.enumerated() {
                    guard motion.progress(for: index) > 0 else { continue }
                    var path = glyph.applying(layout)
                    let bounds = path.boundingRect
                    if index == BrandIntroMotion.letterCount {
                        let scale = motion.dotScale
                        path = path.applying(CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                            tx: bounds.midX * (1 - scale), ty: bounds.midY * (1 - scale)))
                        path = path.offsetBy(dx: 0, dy: motion.dotLift * ratio)
                    }
                    let travel = max(0, size.width - bounds.minX + 4)
                    path = path.offsetBy(dx: travel * motion.remainingTravel(for: index), dy: 0)
                    context.fill(path, with: .color(AppBrand.color))
                }
            }
            .clipped()
            .onChange(of: finished, initial: true) { _, value in
                guard value, !completed else { return }
                completed = true
                onFinished()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppBrand.name)
        .accessibilityIdentifier("tidy.launch.wordmark")
        .onAppear {
            let now = Date()
            started = now
            pausedAt = phase == .active ? nil : now
        }
        .onChange(of: phase) { _, value in
            let now = Date()
            if value != .active {
                if pausedAt == nil { pausedAt = now }
            } else if let pausedAt {
                if let started { self.started = started.addingTimeInterval(now.timeIntervalSince(pausedAt)) }
                self.pausedAt = nil
            }
        }
    }
}

// Keep the background and the wordmark continuous across the handoff.
// The destination is laid out before reveal so the actual header is the target.
struct BrandIntroHost<Destination: View>: View {
    let ready: Bool
    let hasOnboardingHeader: Bool
    var returning: Bool = false
    @ViewBuilder var destination: (_ revealed: Bool, _ headerVisible: Bool) -> Destination

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var assemblyFinished = false
    @State private var revealed = false
    @State private var presented = false
    @State private var moving = false
    @State private var fading = false
    @State private var headerFrame: CGRect?
    @State private var landingFrame: CGRect?

    var body: some View {
        let canHandoff = ready && (assemblyFinished || reduceMotion)
        ZStack {
            if ready {
                destination(revealed, presented)
                    .opacity(hasOnboardingHeader || revealed ? 1 : 0)
                    .allowsHitTesting(presented)
                    .accessibilityHidden(!presented)
            }
            if !presented && !reduceMotion {
                GeometryReader { proxy in
                    let source = proxy.frame(in: .global)
                    let initialScale = BrandWordmarkGeometry.launchScale(width: proxy.size.width)
                    let target = landingFrame ?? source
                    let scale = moving && initialScale > 0
                        ? BrandWordmarkGeometry.headerScale(in: target.size) / initialScale : 1
                    BrandLaunchView(speed: returning ? 1.45 : 1) { assemblyFinished = true }
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect(scale)
                        .offset(x: moving ? target.midX - source.midX : 0,
                                y: moving ? target.midY - source.midY : 0)
                        .opacity(fading ? 0 : 1)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.identity)
            }
        }
        .background(TidyTheme.canvas.ignoresSafeArea())
        .onPreferenceChange(BrandHeaderFrameKey.self) { headerFrame = $0 }
        .task(id: canHandoff) {
            guard canHandoff, !presented, !revealed else { return }
            if reduceMotion {
                revealed = true
                presented = true
                return
            }
            // In a late-loading scene, give the destination a layout pass.
            // If no valid target is available, fall back to a clean fade.
            if hasOnboardingHeader && headerFrame == nil {
                try? await Task.sleep(for: .milliseconds(64))
                guard !Task.isCancelled else { return }
            }
            if hasOnboardingHeader, let frame = headerFrame, !frame.isEmpty {
                landingFrame = frame
                revealed = true
                withAnimation(.timingCurve(0.36, 0, 0.25, 1, duration: 0.92),
                              completionCriteria: .logicallyComplete) {
                    moving = true
                } completion: {
                    presented = true
                }
            } else {
                withAnimation(.easeOut(duration: 0.22), completionCriteria: .logicallyComplete) {
                    fading = true
                    revealed = true
                } completion: {
                    presented = true
                }
            }
        }
        .onChange(of: reduceMotion) { _, value in
            if value && ready {
                revealed = true
                presented = true
            }
        }
    }
}

// Stagger only the content, never the header or the entire screen.
private struct BrandEntranceModifier: ViewModifier {
    let revealed: Bool
    let delay: Double
    let travel: CGFloat
    let initialScale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(revealed ? 1 : 0)
            .offset(y: revealed || reduceMotion ? 0 : travel)
            .scaleEffect(revealed || reduceMotion ? 1 : initialScale)
            .animation(reduceMotion ? nil : .timingCurve(0.18, 0.78, 0.25, 1, duration: 0.34).delay(delay),
                       value: revealed)
    }
}

extension View {
    func brandEntrance(_ revealed: Bool, delay: Double, travel: CGFloat = 10, initialScale: CGFloat = 1) -> some View {
        modifier(BrandEntranceModifier(revealed: revealed, delay: delay, travel: travel, initialScale: initialScale))
    }
}

// Replaying the introduction never changes PhotoKit access or saved decisions.
struct BrandIntroReplay: View {
    let access: PhotoAccess
    let onDone: () -> Void

    var body: some View {
        BrandIntroHost(ready: true, hasOnboardingHeader: true) { revealed, headerVisible in
            PermissionView(access: access, busy: false, request: onDone, previewOnly: true,
                           introRevealed: revealed, introHeaderVisible: headerVisible)
        }
    }
}
