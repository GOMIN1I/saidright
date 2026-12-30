import AppKit
import SaidrightCore
import SwiftUI

/// Semantic design tokens. Views use these names, never raw values, so the visual system
/// can be tuned in one place. See docs/DESIGN.md for rationale.
enum DS {
    enum Palette {
        /// Recording / live signal. Matches the capsule default.
        static let signal = Color(hex: 0x4F9DFF)
        /// Processing / AI work.
        static let process = Color(hex: 0xFF4FA3)
        static let success = Color(nsColor: .systemGreen)
        static let warning = Color(hex: 0xE89A00)
        static let danger = Color(nsColor: .systemRed)
        static let added = Color(nsColor: .systemGreen)
        static let removed = Color(nsColor: .systemRed)
        // The system's label greys are made for white and fall below 4.5:1 on the indigo.
        static let secondaryText = Color.dynamic(light: 0x4C5573, dark: 0xB1BAD9)
        static let tertiaryText = Color.dynamic(light: 0x5C6584, dark: 0x959FC3)
        static let hairline = Color(nsColor: .separatorColor)
        /// Calm reading surface for feedback and transcripts.
        static let readingSurface = Color.dynamic(light: 0xFFFFFF, dark: 0x171F42)
        static let quietFill = Color(nsColor: .quaternaryLabelColor).opacity(0.5)
    }

    /// Saidright's own colours, taken from the app icon: the deep indigo tile (lighter at the
    /// top, darker at the bottom), the voice-blue bars and the coral cursor. Each surface has a
    /// light and a dark shade and follows the window's appearance (docs/DESIGN.md → Brand colour).
    enum Brand {
        /// Icon tile, top and bottom.
        static let indigoTop = Color(hex: 0x2A3A78)
        static let indigoBottom = Color(hex: 0x111833)
        static let voice = Color(hex: 0x3D6BFF)
        static let coral = Color(hex: 0xFF5A4E)
        /// The cursor's coral, deep enough for white text on it (4.6:1).
        static let coralAction = Color(hex: 0xD93D32)
        /// Coral-pink of the product page: warm accents next to the voice blue.
        static let rose = Color(hex: 0xFF5257)
        static let violet = Color(hex: 0x7B5CFF)
        static let paper = Color(hex: 0xF6F3EC)

        /// Window background: a whisper of indigo on white, deep indigo at night.
        static let canvas = Color.dynamic(light: 0xF2F4FB, dark: 0x0C1128)
        /// Sidebar and secondary areas.
        static let sidebar = Color.dynamic(light: 0xE8ECF8, dark: 0x0A0F26)
        /// Cards and grouped settings.
        static let card = Color.dynamic(light: 0xFFFFFF, dark: 0x171F42)
        static let cardEdge = Color.dynamic(light: 0x2A3A78, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.08)
        /// Controls: voice blue, lifted in the dark so it keeps its contrast.
        static let accent = Color.dynamic(light: 0x3D6BFF, dark: 0x5E7DFF)
        /// Small blue text over the moving silk.
        static let accentText = Color.dynamic(light: 0x2F55D4, dark: 0xA9C0FF)
        /// Prominent controls: the plain voice blue of the icon's bars.
        static let action = Color(hex: 0x3D6BFF)
    }

    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum Radius {
        static let small: CGFloat = 6
        static let control: CGFloat = 10
        static let surface: CGFloat = 14
    }

    enum Size {
        static let mainWidth: CGFloat = 400
        static let recordButton: CGFloat = 60
        static let minTarget: CGFloat = 28
    }

    enum Font {
        static let headline = SwiftUI.Font.system(size: 17, weight: .semibold)
        static let body = SwiftUI.Font.system(size: 13)
        static let reading = SwiftUI.Font.system(size: 14)
        static let caption = SwiftUI.Font.system(size: 11)
        static let mono = SwiftUI.Font.system(size: 11, design: .monospaced)
        static let sectionTitle = SwiftUI.Font.system(size: 11, weight: .semibold)
    }

    enum Motion {
        static let quick = Animation.easeOut(duration: 0.15)
        static let standard = Animation.spring(response: 0.32, dampingFraction: 0.82)
    }
}

extension Color {
    /// A colour that resolves per appearance (light / dark), like the system's own colours.
    static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        func ns(_ hex: UInt32, _ alpha: CGFloat) -> NSColor {
            NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
        }
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? ns(dark, darkAlpha) : ns(light, lightAlpha)
        })
    }
}

private struct BrandTintKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// True when windows use Saidright's colours (Settings → Appearance → Window colour).
    var brandTint: Bool {
        get { self[BrandTintKey.self] }
        set { self[BrandTintKey.self] = newValue }
    }
}

/// Surfaces that follow the window colour setting.
enum Surface {
    static func canvas(_ brand: Bool) -> Color { brand ? DS.Brand.canvas : Color(nsColor: .windowBackgroundColor) }
    static func card(_ brand: Bool) -> Color { brand ? DS.Brand.card : Color(nsColor: .controlBackgroundColor) }
    static func cardEdge(_ brand: Bool) -> Color { brand ? DS.Brand.cardEdge : DS.Palette.hairline.opacity(0.5) }
    static func accent(_ brand: Bool) -> Color { brand ? DS.Brand.accent : DS.Palette.signal }
}

/// Root of every window: the window colour, the accent for controls, and the setting in the
/// environment for nested surfaces.
struct BrandWindow: ViewModifier {
    var tint: WindowTint
    /// Split-view windows (Settings) need the colour as the window's container background so the
    /// detail column shows it. Elsewhere it is a plain background layer: as a container
    /// background it is drawn over the close / minimise / zoom buttons of a hidden title bar.
    var container = false
    /// The everyday window and the introduction are alive; windows for reading and settings are still.
    var living = false
    func body(content: Content) -> some View {
        let brand = tint == .saidright
        let styled = content
            .environment(\.brandTint, brand)
            .environment(\.locale, Localizer.shared.locale)
            .tint(Surface.accent(brand))
        if container, #available(macOS 15.0, *) {
            styled.containerBackground(for: .window) { WindowBackdrop(brand: brand, living: living) }
        } else {
            styled.background(WindowBackdrop(brand: brand, living: living).ignoresSafeArea())
        }
    }
}

/// The window colour: plain grey for System, Saidright's indigo otherwise, as living silk in the main window.
struct WindowBackdrop: View {
    var brand: Bool
    var living = false
    var body: some View {
        Group {
            if brand, living { Iridescence().ignoresSafeArea() } else if brand { DS.Brand.canvas } else { Color(nsColor: .windowBackgroundColor) }
        }
        // Windows whose content is pulled into the hidden title bar (the main window) are laid
        // out below it; reaching up keeps the title-bar band in the window colour instead of the
        // system's grey backdrop. The window clips what lies above its top edge.
        .padding(.top, -60)
    }
}

extension View {
    func brandWindow(_ tint: WindowTint, container: Bool = false, living: Bool = false) -> some View { modifier(BrandWindow(tint: tint, container: container, living: living)) }
}

/// Glass on macOS 26+ for floating controls only; a quiet material elsewhere and when
/// Reduce Transparency is on.
struct GlassBackground<S: Shape>: ViewModifier {
    var shape: S
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Color(nsColor: .controlBackgroundColor), in: shape).overlay(shape.stroke(DS.Palette.hairline, lineWidth: 1))
        } else if #available(macOS 26.0, *) {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            content.background(.regularMaterial, in: shape).overlay(shape.stroke(DS.Palette.hairline.opacity(0.6), lineWidth: 0.5))
        }
    }
}

/// Groups neighbouring glass elements so they sample one another consistently (macOS 26+).
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: Content
    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

extension View {
    func glass<S: Shape>(_ shape: S, interactive: Bool = false) -> some View { modifier(GlassBackground(shape: shape, interactive: interactive)) }

    /// Section label in small caps style, used instead of nested cards.
    func sectionLabel() -> some View { font(DS.Font.sectionTitle).foregroundStyle(DS.Palette.secondaryText).textCase(.uppercase) }
}

/// Small coloured dot plus text; colour is never the only signal (text always present).
/// The pulsing variant is a separate view so its repeating animation is torn down when it stops.
struct StatusDot: View {
    var color: Color
    var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if pulsing && !reduceMotion { PulsingDot(color: color) } else { Circle().fill(color) }
        }
        .frame(width: 7, height: 7)
        .accessibilityHidden(true)
    }
}

private struct PulsingDot: View {
    var color: Color
    @State private var on = false
    var body: some View {
        Circle().fill(color)
            .opacity(on ? 1 : 0.35)
            .animation(.easeInOut(duration: 0.8).repeatForever(), value: on)
            .onAppear { on = true }
    }
}

struct PillButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.brandTint) private var brand
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 5)
            .frame(minHeight: DS.Size.minTarget - 4)
            .background(prominent ? AnyShapeStyle(brand ? DS.Brand.action : DS.Palette.signal) : AnyShapeStyle(DS.Palette.quietFill), in: Capsule())
            .foregroundStyle(prominent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}
