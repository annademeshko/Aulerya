import SwiftUI
import UIKit
import CoreText

enum TidyTheme {
    static let canvas = Color(light: 0xFEF9FF, dark: 0x121318)
    static let ink = Color(light: 0x20212A, dark: 0xF5F6FA)
    static let muted = Color(light: 0x5E6270, dark: 0xB9BDCA, increasedLight: 0x454954, increasedDark: 0xDEE1EA)
    // Flat surfaces remain distinct from the canvas without decorative outlines.
    static let card = Color(light: 0xF3EDF6, dark: 0x292C36, increasedLight: 0xE9E0EF, increasedDark: 0x353945)
    static let libraryCardRadius: CGFloat = 22
    static let photosSurfaceHex: UInt32 = 0xF9E4EF
    static let videosSurfaceHex: UInt32 = 0xDCE9F9
    // Match the approved rendered folder fronts, not their underlying material tint.
    static let storagePhotos = categoryFront(photosSurfaceHex)
    static let storageVideos = categoryFront(videosSurfaceHex)

    static func categoryFront(_ base: UInt32) -> Color {
        switch base {
        case photosSurfaceHex: return Color(light: 0xFFE4F1, dark: 0x503248, increasedLight: 0xD996B9)
        case videosSurfaceHex: return Color(light: 0xDBEBFF, dark: 0x2B3D51, increasedLight: 0x89ADD9)
        case 0xF5E5B1: return Color(light: 0xFDE9B1, dark: 0x433C2A)
        case 0xE9DDF8: return Color(light: 0xEDDFFF, dark: 0x3D304F)
        default: return semanticSurface(base)
        }
    }
    static let storageOverviewSurface = Color(light: 0xFFF3B5, dark: 0x45402A)
    static let storageAvailable = Color(light: 0xE3EFC7, dark: 0x35432C, increasedLight: 0xA1BB72)
    static let blue = Color(light: 0x2457C4, dark: 0x81A9FF)
    // Filled controls and informational accents have separate contrast roles.
    static let primaryTint = Color(light: 0x300577, dark: 0x7143BD)
    static let accentInk = Color(light: 0x300577, dark: 0xC5A5FF)
    static let progressFill = accentInk
    static let playbackFill = Color(hex: 0xC5A5FF)
    static let destructiveTint = Color(light: 0x870015, dark: 0xA52D43)
    static let destructiveInk = Color(light: 0x870015, dark: 0xFFA8B5)
    static let removeGlassTint = Color(light: 0xFCE6E9, dark: 0x592E39)
    static let badge = Color(light: 0xE2EBFC, dark: 0x303541)
    static let progressTrackOpacity: Double = 0.20
    static let progressTrack = progressFill.opacity(progressTrackOpacity)
    static let disclosureInk = Color(light: 0x8A7C9F, dark: 0xB9ADC9, increasedLight: 0x5E526E, increasedDark: 0xE2D6F1)
    static let track = Color(light: 0xD7DAE3, dark: 0x505563)
    static let semanticInk = Color(light: 0x20212A, dark: 0xF5F6FA)
    static let semanticMuted = Color(light: 0x575565, dark: 0xD2CFDA, increasedLight: 0x3D3B4A, increasedDark: 0xF0EDF6)
    static let semanticBadge = Color(light: 0xFFFFFF, dark: 0x171820).opacity(0.65)
    static func semanticSurface(_ light: UInt32) -> Color {
        let dark: UInt32
        switch light {
        case 0xF5E5B1: dark = 0x433C2A
        case 0xDCE9F9: dark = 0x2B3D51
        case 0xE9DDF8, 0xEAE7FA, 0xEEE7FA: dark = 0x3D304F
        case 0xE5EFCE, 0xECF4D6: dark = 0x35432C
        case 0xF9E4EF: dark = 0x503248
        case 0xE4F1FB: dark = 0x2B3D51
        case 0xFBE7E3: dark = 0x513438
        case 0xFBE9DD: dark = 0x50392F
        default: dark = 0x383440
        }
        return Color(light: light, dark: dark)
    }
    static let cardShadow = Color(light: 0x31394D, dark: 0x000000).opacity(0.07)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }

    init(light: UInt32, dark: UInt32, increasedLight: UInt32? = nil, increasedDark: UInt32? = nil) {
        self.init(uiColor: UIColor { traits in
            let highContrast = traits.accessibilityContrast == .high
            let hex = traits.userInterfaceStyle == .dark
                ? (highContrast ? increasedDark ?? dark : dark)
                : (highContrast ? increasedLight ?? light : light)
            return UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
}

@MainActor
enum TidyFonts {
    static func register() {
        for name in ["Archivo", "Gabarito"] {
            if let url = Bundle.module.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }

    static func display(_ size: CGFloat) -> Font {
        font(family: "Archivo", weight: 800, size: size, relative: .title, fallback: .heavy)
    }

    static func ui(_ size: CGFloat, weight: Int = 400) -> Font {
        font(family: "Gabarito", weight: weight, size: size, relative: .body, fallback: weight >= 800 ? .heavy : weight >= 700 ? .bold : weight >= 600 ? .semibold : weight >= 500 ? .medium : .regular)
    }

    // Use the actual named instances exposed by the bundled variable fonts.
    static func postScriptName(family: String, weight: Int) -> String {
        if family == "Archivo" { return "ArchivoRoman-ExtraBold" }
        switch weight {
        case 500: return "Gabarito-Regular_Medium"
        case 600: return "Gabarito-Regular_SemiBold"
        case 700: return "Gabarito-Regular_Bold"
        case 800: return "Gabarito-Regular_ExtraBold"
        default: return "Gabarito-Regular"
        }
    }

    private static func font(family: String, weight: Int, size: CGFloat, relative: Font.TextStyle, fallback: Font.Weight) -> Font {
        let name = postScriptName(family: family, weight: weight)
        if UIFont(name: name, size: size) != nil { return .custom(name, size: size, relativeTo: relative) }
        let base = family == "Archivo" ? "Archivo-SemiBold" : "Gabarito-Regular"
        if UIFont(name: base, size: size) != nil { return .custom(base, size: size, relativeTo: relative).weight(fallback) }
        return .system(size: size, weight: fallback)
    }
}

// SF Symbols are the single source for functional iconography.
struct TidyGlyph: View {
    let name: String
    var size: CGFloat = 20
    private var symbol: String {
        switch name {
        case "BackGlyph": "chevron.left"
        case "ChevronRight": "chevron.right"
        case "UndoGlyph": "arrow.uturn.backward"
        case "SettingsGlyph": "gearshape"
        case "TrashGlyph": "trash"
        case "KeepGlyph": "checkmark"
        case "ArrowRight": "arrow.right"
        default: name
        }
    }
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .symbolRenderingMode(.monochrome)
            .frame(width: size + 4, height: size + 4)
            .accessibilityHidden(true)
    }
}

// Functional controls use the system material. No custom optical overlays.
struct PrimaryAction: View {
    let title: String
    var destructive = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(TidyFonts.ui(17, weight: 600))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .tint(destructive ? TidyTheme.destructiveTint : TidyTheme.primaryTint)
    }
}

struct GlassTextButton: View {
    let title: String
    var minWidth: CGFloat = 88
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(TidyFonts.ui(15, weight: 600))
                .frame(minWidth: max(44, minWidth - 24), minHeight: 32)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.regular)
        .foregroundStyle(TidyTheme.ink)
    }
}

struct GlassIconButton: View {
    let glyph: String
    let label: String
    var size: CGFloat = 44
    var prominent: Bool = false
    var destructive: Bool = false
    var action: () -> Void
    private var material: Glass {
        if destructive { return .regular.tint(TidyTheme.removeGlassTint) }
        return .regular
    }
    var body: some View {
        // Put the exact dimensions INSIDE the button label/material, not
        // around the system's intrinsically sized control.
        Button(action: action) {
            TidyGlyph(name: glyph, size: size > 50 ? 28 : 20)
                .foregroundStyle(prominent ? .white : destructive ? TidyTheme.destructiveInk : TidyTheme.ink)
                .frame(width: size, height: size)
                .contentShape(Circle())
                .glassEffect(prominent ? .regular.tint(TidyTheme.primaryTint).interactive() : material.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// Informational feedback is not a button; use an opaque, legible brand badge over media.
struct SwipeFeedbackBadge: View {
    let keeping: Bool
    var body: some View {
        HStack(spacing: 10) {
            TidyGlyph(name: keeping ? "KeepGlyph" : "TrashGlyph", size: 20)
            Text(keeping ? "Keep it" : "Let it go")
                .font(TidyFonts.ui(18, weight: 600))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 15)
        .frame(minWidth: keeping ? 138 : 145, minHeight: 44)
        .background(keeping ? TidyTheme.primaryTint : TidyTheme.destructiveTint, in: .capsule)
        .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct TidyProgress: View {
    let fraction: Double
    var height: CGFloat = 4
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(TidyTheme.progressTrack)
                Capsule().fill(TidyTheme.progressFill).frame(width: proxy.size.width * max(0, min(fraction, 1)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}


// Shared borderless surface for Library, onboarding, and Profile cards.
extension View {
    func libraryCardSurface() -> some View {
        self.background(TidyTheme.card, in: .rect(cornerRadius: TidyTheme.libraryCardRadius))
    }
}
