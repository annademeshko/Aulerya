import SwiftUI

// The entire card is a folder silhouette, not an icon on a rectangular card.
struct FolderSilhouette: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let r = min(19, w * 0.12), tab = w * 0.43, top = CGFloat(16)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: r))
        p.addQuadCurve(to: CGPoint(x: r, y: 0), control: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: tab - 8, y: 0))
        p.addQuadCurve(to: CGPoint(x: tab + 6, y: 7), control: CGPoint(x: tab, y: 0))
        p.addLine(to: CGPoint(x: tab + 12, y: 12))
        p.addQuadCurve(to: CGPoint(x: tab + 21, y: top), control: CGPoint(x: tab + 17, y: top))
        p.addLine(to: CGPoint(x: w-r, y: top))
        p.addQuadCurve(to: CGPoint(x: w, y: top+r), control: CGPoint(x: w, y: top))
        p.addLine(to: CGPoint(x: w, y: h-r))
        p.addQuadCurve(to: CGPoint(x: w-r, y: h), control: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: r, y: h))
        p.addQuadCurve(to: CGPoint(x: 0, y: h-r), control: CGPoint(x: 0, y: h))
        p.closeSubpath()
        return p
    }
}

// A folder has a separate back shell and a translucent satin front pocket.
// This is a content surface, not a simulated system Liquid Glass control.
private struct FrostedFolderSurface: View {
    let tint: Color
    let front: Color
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let silhouette = FolderSilhouette()
        let pocket = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let dark = scheme == .dark
        ZStack {
            silhouette
                .fill(tint.mix(with: .white, by: dark ? 0.10 : 0.16)
                    .shadow(.inner(color: .white.opacity(dark ? 0.13 : 0.78), radius: 2, x: 0, y: 1)))
                .shadow(color: dark ? .black.opacity(0.20) : tint.opacity(0.24), radius: dark ? 5 : 9, y: 4)
                .saturation(dark ? 1 : 1.30)
            Group {
                if reduceTransparency { pocket.fill(tint) }
                else { pocket.fill(.regularMaterial) }
            }
                .overlay {
                    pocket.fill(front.opacity(reduceTransparency ? 1 : dark ? 0.92 : 0.98)
                        .shadow(.inner(color: .white.opacity(dark ? 0.09 : 0.80), radius: dark ? 2 : 4, x: 0, y: 2))
                        .shadow(.inner(color: tint.opacity(0.12), radius: 5, x: 0, y: -2)))
                }
                .overlay {
                    pocket.strokeBorder(.white.opacity(dark ? 0.10 : 0.55), lineWidth: 0.65)
                }
                .shadow(color: tint.opacity(dark ? 0 : 0.10), radius: 4, y: 1)
                .padding(.horizontal, 1.5)
                .padding(.top, 19)
                .padding(.bottom, 2)
            Capsule()
                .fill(.white.opacity(dark ? 0.10 : 0.58))
                .frame(height: 1.5)
                .blur(radius: 0.7)
                .padding(.horizontal, 14)
                .padding(.top, 20)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct FolderCard: View {
    let title: String
    let subtitle: String
    let count: String
    let symbol: String
    let color: UInt32
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(TidyFonts.ui(19, weight: 700))
                    Text(subtitle).font(TidyFonts.ui(14, weight: 500))
                        .foregroundStyle(TidyTheme.semanticMuted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 10)
                countBadge
            }
            .foregroundStyle(TidyTheme.semanticInk)
            .padding(.horizontal, 16).padding(.top, 32).padding(.bottom, 12)
            .frame(maxWidth: .infinity, minHeight: 144, alignment: .leading)
            .background {
                FrostedFolderSurface(tint: TidyTheme.semanticSurface(color), front: TidyTheme.categoryFront(color))
                    .overlay(alignment: .topTrailing) {
                        if !dynamicType.isAccessibilitySize {
                            motif
                                .frame(width: 60, height: 60)
                                .padding(.trailing, 10).padding(.top, 56)
                        }
                    }
            }
            .contentShape(FolderSilhouette())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private var motif: some View {
        ZStack {
            if symbol == "photo.stack" {
                Image(systemName: "photo")
                    .font(.system(size: 44, weight: .semibold))
                    .offset(x: 4, y: -4).opacity(0.48)
                Image(systemName: "photo")
                    .font(.system(size: 44, weight: .medium))
                    .offset(x: -4, y: 4)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 48, weight: .semibold))
            }
        }
        .foregroundStyle(.white)
        .opacity(scheme == .dark ? 0.17 : symbol == "sparkles" ? 0.40 : 0.54)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private var countBadge: some View {
        Text(count).font(TidyFonts.ui(13, weight: 600)).monospacedDigit()
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(TidyTheme.semanticBadge, in: .capsule)
    }
}
