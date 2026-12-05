import SwiftUI

/// Two looks. Standard: system materials and the show's artwork colours.
/// Simple: a calm slate-teal look modelled on Tessera, with card rows and fewer decorations.
enum Skin: String, CaseIterable, Identifiable {
    case standard, simple
    var id: String { rawValue }
    var label: String { self == .standard ? "Standard" : "Simple" }
}

struct Theme {
    var skin: Skin
    var accent: Color
    var secondaryText: Color
    var rowBackground: Color
    var showsDecorations: Bool

    static let standard = Theme(skin: .standard, accent: .orange, secondaryText: .secondary,
                                rowBackground: .clear, showsDecorations: true)
    static let simple = Theme(skin: .simple, accent: Color(red: 0.36, green: 0.78, blue: 0.78),
                              secondaryText: Color(red: 0.65, green: 0.72, blue: 0.77),
                              rowBackground: Color.white.opacity(0.07), showsDecorations: false)

    static func of(_ skin: Skin) -> Theme { skin == .simple ? .simple : .standard }

    var usesCards: Bool { skin == .simple }
    var colorScheme: ColorScheme? { skin == .simple ? .dark : nil }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme.standard }
extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Full-screen background for the current skin. Content scrolls over it; glass stays on controls only.
struct SkinBackground: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        switch theme.skin {
        case .standard:
            Color.clear.background(.background)
        case .simple:
            if reduceTransparency {
                Color(red: 0.09, green: 0.15, blue: 0.23)
            } else {
                RadialGradient(colors: [Color(red: 0.18, green: 0.35, blue: 0.42),
                                        Color(red: 0.10, green: 0.18, blue: 0.24),
                                        Color(red: 0.06, green: 0.10, blue: 0.14)],
                               center: UnitPoint(x: 0.2, y: 0), startRadius: 20, endRadius: 900)
            }
        }
    }
}

/// Row container: a hairline-separated row in Standard, a rounded card in Simple. Never glass.
struct RowContainer<Content: View>: View {
    @Environment(\.theme) private var theme
    @ViewBuilder var content: Content

    var body: some View {
        if theme.usesCards {
            content
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.rowBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else {
            VStack(spacing: 0) {
                content.padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
                Divider()
            }
            // The whole row is the hit target, not just its text (plain-style links ignore empty space).
            .contentShape(Rectangle())
        }
    }
}

extension View {
    /// Applies the skin's environment, accent and colour scheme.
    func skinned(_ skin: Skin) -> some View {
        let theme = Theme.of(skin)
        return self
            .environment(\.theme, theme)
            .tint(theme.accent)
            .preferredColorScheme(theme.colorScheme)
    }

    /// Glass for floating controls only (mini-player, transport, pills). Falls back to a solid fill
    /// automatically when Reduce Transparency is on, because the system glass handles that setting.
    func controlGlass<S: Shape>(in shape: S, interactive: Bool = true) -> some View {
        glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
    }
}

/// Deterministic colour for shows without artwork, so placeholders stay stable.
func placeholderColor(for text: String) -> Color {
    let palette: [Color] = [.blue, .indigo, .orange, .green, .pink, .teal, .purple, .brown]
    let h = text.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
    return palette[h % palette.count]
}
