import SwiftUI

/// Two looks. Aegean (default): the approved dark slate-blue design with a teal glow, card rows and teal accent,
/// the same family as Tessera. Light: the same layout on a pale sea-glass backdrop.
///
/// The app used to default to a "Standard" look that drew the system background. On a light-mode device that is
/// plain white, so the Liquid Glass controls had nothing to refract and the app looked unstyled. Every screen now
/// draws the skin's backdrop and Aegean forces the dark colour scheme, whatever the system setting.
enum Skin: String, CaseIterable, Identifiable {
    case aegean, light
    var id: String { rawValue }
    var label: String { self == .aegean ? String(localized: "Aegean", comment: "Look: the dark sea-blue design") : String(localized: "Light", comment: "Look: the pale design") }

    /// Unknown or retired values (the old "standard" and "simple") fall back to Aegean.
    init(stored: String) { self = Skin(rawValue: stored) ?? .aegean }
}

struct Theme {
    var skin: Skin
    var accent: Color
    /// Text and icons drawn on the accent colour.
    var onAccent: Color
    var secondaryText: Color
    var rowBackground: Color
    var hairline: Color
    var showsDecorations = true
    var usesCards = true

    var colorScheme: ColorScheme { skin == .aegean ? .dark : .light }

    // Aegean palette, taken from the approved mock-up (docs/design/iphone-mockup-tessera-skin.html).
    static let aegeanGlowTop = Color(hex: 0x2E5A6A)
    static let aegeanMid = Color(hex: 0x1A2D3C)
    static let aegeanDeep = Color(hex: 0x0F1A24)
    static let aegeanSolid = Color(hex: 0x16263A)

    /// - Parameters:
    ///   - highContrast: Increase Contrast is on; secondary text moves closer to primary.
    ///   - solid: Reduce Transparency is on; card fills become opaque.
    static func of(_ skin: Skin, highContrast: Bool = false, solid: Bool = false) -> Theme {
        switch skin {
        case .aegean:
            // #A6B7C3 on the darkest card colour is about 7:1; the accent #5CC8C8 about 8:1.
            Theme(skin: .aegean, accent: Color(hex: 0x5CC8C8), onAccent: Color(hex: 0x0F1C26),
                  secondaryText: highContrast ? Color(hex: 0xD6E0E6) : Color(hex: 0xA6B7C3),
                  rowBackground: solid ? Color(hex: 0x223649) : Color.white.opacity(highContrast ? 0.12 : 0.07),
                  hairline: Color.white.opacity(highContrast ? 0.3 : 0.09))
        case .light:
            // #0E6E78 on white is about 5.9:1; #4A5C68 about 6.9:1.
            Theme(skin: .light, accent: Color(hex: 0x0E6E78), onAccent: .white,
                  secondaryText: highContrast ? Color(hex: 0x26343D) : Color(hex: 0x4A5C68),
                  rowBackground: solid ? .white : Color.white.opacity(highContrast ? 0.95 : 0.72),
                  hairline: Color.black.opacity(highContrast ? 0.3 : 0.1))
        }
    }

    static let aegean = Theme.of(.aegean)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme.aegean }
extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Full-screen backdrop for the current skin: a soft teal glow from the top over deep slate blue.
/// Content scrolls over it; glass stays on controls only. Solid under Reduce Transparency.
struct SkinBackground: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        switch theme.skin {
        case .aegean:
            if reduceTransparency {
                Theme.aegeanSolid
            } else {
                ZStack {
                    LinearGradient(colors: [Theme.aegeanMid, Theme.aegeanDeep], startPoint: .top, endPoint: .bottom)
                    RadialGradient(colors: [Theme.aegeanGlowTop, Theme.aegeanGlowTop.opacity(0)],
                                   center: UnitPoint(x: 0.2, y: 0), startRadius: 0, endRadius: 520)
                }
            }
        case .light:
            if reduceTransparency {
                Color(hex: 0xEEF3F5)
            } else {
                ZStack {
                    LinearGradient(colors: [Color(hex: 0xF4F8F9), Color(hex: 0xE3ECEF)], startPoint: .top, endPoint: .bottom)
                    RadialGradient(colors: [Color(hex: 0x9ED8DC).opacity(0.55), .clear],
                                   center: UnitPoint(x: 0.2, y: 0), startRadius: 0, endRadius: 520)
                }
            }
        }
    }
}

/// Row container: a translucent rounded card (never glass), or a hairline row for dense lists such as chapters.
struct RowContainer<Content: View>: View {
    var cards = true
    @Environment(\.theme) private var theme
    @ViewBuilder var content: Content

    var body: some View {
        if cards {
            content
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.rowBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else {
            VStack(spacing: 0) {
                content.padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
                Rectangle().fill(theme.hairline).frame(height: 1)
            }
            // The whole row is the hit target, not just its text (plain-style links ignore empty space).
            .contentShape(Rectangle())
        }
    }
}

/// Applies the skin's theme, accent and colour scheme, adjusted for Increase Contrast and Reduce Transparency.
private struct Skinned: ViewModifier {
    let skin: Skin
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let theme = Theme.of(skin, highContrast: contrast == .increased, solid: reduceTransparency)
        content
            .environment(\.theme, theme)
            .tint(theme.accent)
            .preferredColorScheme(theme.colorScheme)
    }
}

extension View {
    func skinned(_ skin: Skin) -> some View { modifier(Skinned(skin: skin)) }

    /// Glass for floating controls only (mini-player, transport, pills). The system glass turns solid by itself
    /// when Reduce Transparency is on.
    func controlGlass<S: Shape>(in shape: S, interactive: Bool = true) -> some View {
        glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
    }

    /// The main action on a screen: a filled accent button with text in `theme.onAccent`. On the Aegean teal that
    /// is dark ink (about 8.7:1); the system's white label would be about 2:1.
    func prominentButton() -> some View { modifier(ProminentButton()) }

    /// A secondary glass button. On macOS the system glass style fills itself with the app tint and forces a white
    /// label (about 2:1 on the Aegean teal, invisible in Light), so there the app draws the glass itself.
    func glassButton() -> some View {
        #if os(macOS)
        buttonStyle(MacGlassButtonStyle())
        #else
        buttonStyle(.glass)
        #endif
    }

    /// The skin's backdrop behind a scrolling screen, form or sheet.
    func skinBackdrop() -> some View {
        #if os(tvOS)
        background(SkinBackground().ignoresSafeArea()) // tvOS lists draw no content background to hide
        #else
        scrollContentBackground(.hidden).background(SkinBackground().ignoresSafeArea())
        #endif
    }
}

/// Deterministic colour for shows without artwork, so placeholders stay stable.
func placeholderColor(for text: String) -> Color {
    let palette: [Color] = [Color(hex: 0x3B5BDB), Color(hex: 0x5F3DC4), Color(hex: 0xC2410C), Color(hex: 0x2B8A3E),
                            Color(hex: 0xA61E4D), Color(hex: 0x0B7285), Color(hex: 0x862E9C), Color(hex: 0x8A5A00)]
    let h = text.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
    return palette[h % palette.count]
}

/// Segmented choice as a glass pill with a solid selected segment, as in the mock-ups (Now Playing panels,
/// Library sections). Each segment is a button with the selected trait, for VoiceOver and UI tests.
struct PillPicker<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    var compact = false
    @Environment(\.theme) private var theme
    @Namespace private var ns

    var body: some View {
        // Full-width pills share space by each name's length, so a long word (Greek, French) isn't squeezed
        // into an equal quarter while a short one has room to spare.
        let row = compact ? AnyLayout(HStackLayout(spacing: 2)) : AnyLayout(ProportionalHStack(spacing: 2))
        row {
            ForEach(options, id: \.0) { value, title in
                let on = value == selection
                Button { selection = value } label: {
                    Text(title).font((compact ? Font.footnote : .subheadline).weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on ? (theme.skin == .aegean ? Color(hex: 0x12172B) : .white) : .primary)
                        .padding(.horizontal, compact ? 12 : 8)
                        .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 30 : 36)
                        .background {
                            if on {
                                Capsule().fill(theme.skin == .aegean ? Color.white.opacity(0.92) : theme.accent)
                                    .matchedGeometryEffect(id: "selected", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("pill-\(String(describing: value))")
            }
        }
        .padding(4)
        .controlGlass(in: Capsule(), interactive: false)
        .animation(.snappy, value: selection)
        // Segments share one row; past this size the names no longer fit (VoiceOver and Large Content still work).
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

private struct ProminentButton: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content.buttonStyle(AccentButtonStyle(theme: theme))
    }
}

/// Filled accent capsule with `onAccent` text. The system prominent styles force a white label on macOS, which
/// is unreadable on the Aegean teal, so the app draws this one itself.
struct AccentButtonStyle: ButtonStyle {
    let theme: Theme
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(theme.onAccent)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(theme.accent.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

#if os(macOS)
/// Glass capsule with the normal text colour, for macOS (see `glassButton()`).
struct MacGlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .contentShape(Capsule())
            .glassEffect(.regular.interactive(), in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
#endif

/// Places its children in a row at their natural widths, sharing any spare width equally. When they don't fit,
/// each gets a share of the width in proportion to its natural width (text then scales down evenly).
struct ProportionalHStack: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let natural = ideals.map(\.width).reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: proposal.width ?? natural, height: ideals.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified).width }
        let available = bounds.width - spacing * CGFloat(max(0, subviews.count - 1))
        let total = ideals.reduce(0, +)
        let widths = total <= 0 ? ideals
            : total <= available ? ideals.map { $0 + (available - total) / CGFloat(ideals.count) }
            : ideals.map { $0 * available / total }
        var x = bounds.minX
        for (i, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                          proposal: ProposedViewSize(width: widths[i], height: bounds.height))
            x += widths[i] + spacing
        }
    }
}
