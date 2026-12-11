//  Theme.swift — shared colours, type and spacing for the Mac interface.
//
//  Views use these tokens so a theme change reaches the whole page. Appearance selects the light
//  or dark values. Type uses fixed system-font sizes; Settings › Appearance scales the complete
//  interface through InterfaceScale, keeping controls and their contents together.

import SwiftUI
import UIKit

enum Theme {

    // MARK: colours (gen.py's names in the comments)

    #if os(iOS) && !targetEnvironment(macCatalyst)
    static let background = ground(dark: AppBackground.darkDefault, light: AppBackground.lightDefault)
    static let panel = ground(dark: 0x1E1E21, light: 0xFFFFFF)
    static let card = ground(dark: 0x28282C, light: 0xF0E9FB)
    static let plot = ground(dark: 0x1A1A1D, light: 0xFBF8FE)
    static let sheet = panel
    static let field = tone(dark: 0x303035, light: 0xE9E1F7)
    static let rule = tone(dark: 0x3A3A40, light: 0xDCD3EC)
    static let text = tone(dark: 0xF5F5F7, light: 0x2E2546)
    static let secondaryText = tone(dark: 0xBDBDC4, light: 0x5E5675)
    // Captions also appear at body-text sizes on cards and recessed fields.
    static let dim = tone(dark: 0xA4A4AC, light: 0x655D79)
    static let faint = dim
    static let onAuroraSecondary = tone(dark: 0xBDBDC4, light: 0x49415C)
    static let accent = Color(uiColor: UIColor { traits in
        let dark = traits.userInterfaceStyle == .dark
        if traits.accessibilityContrast == .high { return UIColor(hex: dark ? 0xB5D0FF : 0x1E3F8F) }
        return UIColor(hex: dark ? 0x8EB7FF : 0x2D55B5)
    })
    static let accentFill = Color(hex: 0x8EB7FF)
    static let onAccent = tone(dark: 0x0F1730, light: 0x1B2547)
    /// Selection is Lilac in both appearances (a chosen tab, chip or row), with Plum on it; actions are Sky
    /// (`accentFill`). A frame or a marker with nothing written on it takes the stronger `selectionFrame`.
    static let selection = tone(dark: 0xE7D6FF, light: 0xE7D6FF)
    static let onSelection = tone(dark: 0x1B1726, light: 0x2E2546)
    static let selectionFrame = tone(dark: 0xE7D6FF, light: 0x8A73C9)
    /// A slider's knob and a ruler's mark: drawn on the page with no label, so they need a frame's contrast.
    static let knob = selectionFrame
    static let danger = Color(uiColor: .systemRed)
    /// The photographic surround stays achromatic, including when a custom page colour is selected.
    static let canvas = Color(hex: 0x1E1E1E)
    /// Around a thumbnail or proof: achromatic in both appearances. Dark pages (develop, export) resolve
    /// `canvas`'s #1E1E1E; the light library a light grey, so a contact sheet is not a row of black blocks.
    static let pictureBackground = tone(dark: 0x1E1E1E, light: 0xE9E9E9)
    static let glassFallback = tone(dark: 0x222226, light: 0xFFFFFF)
    #else
    /// `BG` — the page. The host's ground is black, not the desktop's grey
    /// canvas surround: an OLED page under a photograph. A Mac's and a window's
    /// is a dark blue-grey (`tone`): the owner, 2026-10-24, "the current black
    /// background makes it hard to tell the shadow around the edges" — lighter
    /// than black, darker than Capture One's greys (#2B2D30–#333). Since the same
    /// day it may be chosen there, per mode (Settings › Appearance, `AppBackground`),
    /// and the surfaces marked `ground` below follow it.
    static let background = ground(dark: 0x1A1D22, light: 0xE8EAED)
    /// `CARD` — `Theme.card`: round buttons, chips, cards, grouped rows.
    static let card = ground(dark: 0x30343B, light: 0xD5D8DD)
    /// `PLOT` — `Theme.plot`: the Latitude card and plot grounds.
    static let plot = ground(dark: 0x22262C, light: 0xF4F5F7)
    /// `SHEET` — a sheet's surface over the black app. The plot colour, on purpose.
    static let sheet = plot
    static let pictureBackground = plot
    /// `RULE` — `Theme.rule`: hairlines.
    static let rule = ground(dark: 0x3A3F47, light: 0xC3C7CD)
    /// `FIELD` — a segmented control's track inside a grouped row.
    static let field = ground(dark: 0x3A3F47, light: 0xCDD1D7)
    /// `PANEL` — in-frame panels and banners.
    static let panel = ground(dark: 0x14161A, light: 0xDDE0E4)
    /// `TEXT` — primary text and glyphs.
    static let text = tone(dark: 0xF9F7F3, light: 0x1C1E22)
    /// `TEXT2` — `Theme.secondaryText`.
    static let secondaryText = tone(dark: 0xDAD8D4, light: 0x3E424A)
    /// `DIM` — captions and anything the page is not asking you to read.
    static let dim = tone(dark: 0x898989, light: 0x686D76)
    /// A note's second, quieter paragraph (`#6d6d6b` in gen_flow.py).
    static let faint = tone(dark: 0x6D6D6B, light: 0x8A8F97)
    /// `ACCENT` — **actions and state only**: Process, Export, develop
    /// progress, the selected lens, the level. Selection is never accent.
    static let accent = Color(hex: 0xE1A95F)
    /// `SEL` — selection: the white capsule.
    static let selection = Color.white
    /// `ONSEL` — text on a selection capsule, and on an accent button.
    static let onSelection = Color(hex: 0x0F0E0E)
    static let accentFill = accent
    static let onAccent = onSelection
    /// `SELFRAME` — selection as a frame: a chosen card, a chosen tile.
    static let selectionFrame = tone(dark: 0xFAF8F4, light: 0x1C1E22)
    static let knob = selection
    /// `DANGER` — remove, missing, not connected.
    static let danger = tone(dark: 0xE8796B, light: 0xC4473A)
    #endif
    /// The Latitude meter (the desktop's v4 graph).
    static let latitudeInside = tone(dark: 0x9C9C9A, light: 0x8C9096)
    static let latitudeInsideEdge = tone(dark: 0xD6D5D2, light: 0x5B5F66)
    static let latitudeBeyond = ground(dark: 0x41464E, light: 0xCCD0D6)
    /// An off switch's track (the operating system's own `#3A3A3C`).
    static let toggleOff = ground(dark: 0x3E434B, light: 0xC5C9CF)
    /// The film strip, as an inverted overscan reads (research/overscan/recreate).
    static let rebate = Color(hex: 0x1B120C)
    static let perforation = Color(hex: 0x010102)
    static let edgeInk = Color(hex: 0xF2B24E)

    /// `SCRIM` — the black over whatever a sheet or a menu covers.
    static let scrimOpacity: Double = 0.62
    /// The desktop's one rule for a control that cannot be used: the whole
    /// row, label and control together.
    static let disabledOpacity: Double = 0.38

    // MARK: type

    enum Font {
        /// The one way a view gets a font: the drawing's size and weight.
        static func ui(_ size: CGFloat, _ weight: SwiftUI.Font.Weight = .medium) -> SwiftUI.Font {
            .system(size: size, weight: weight)
        }
        /// A page's own large title: Settings, Sources, Storage.
        static let pageTitle = ui(30, .bold)
        /// A sheet's title.
        static let sheetTitle = ui(19, .bold)
        /// A sheet's line under its title.
        static let sheetSub = ui(12.5)
        /// A row's label where the row is a control (rulers, export rows).
        static let rowLabel = ui(14, .semibold)
        /// A row's label in a grouped list (Settings, Info).
        static let listLabel = ui(15)
        /// A row's value at the trailing edge.
        static let rowValue = ui(14)
        /// `section_label`: small capitals over a group.
        static let sectionLabel = ui(11, .semibold)
        /// `note`: the paragraph under a group.
        static let note = ui(11.5)
        /// The status line under the picture.
        static let status = ui(12)
        /// A chip, off and on.
        static let chip = ui(12.5)
        static let chipOn = ui(12.5, .semibold)
        /// A develop tab, off and on.
        static let tab = ui(13)
        static let tabOn = ui(13, .semibold)
        /// A capsule button's label.
        static let button = ui(16, .semibold)
    }

    // MARK: metrics (points; the drawings are 1 unit = 1 pt)

    enum Metric {
        static func controlHeight(_ desktopHeight: CGFloat) -> CGFloat {
            #if os(iOS) && !targetEnvironment(macCatalyst)
            max(44, desktopHeight)
            #else
            desktopHeight
            #endif
        }
        /// The drawings' page: reference device. A layout may assume nothing
        /// wider or narrower than a host; it must not assume exactly this.
        static let designWidth: CGFloat = 393
        static let designHeight: CGFloat = 852
        /// A page's side margin.
        static let margin: CGFloat = 16
        /// A grouped box's corner, and a sheet's top corners.
        static let groupRadius: CGFloat = 12
        static let sheetRadius: CGFloat = 26
        /// A film or paper card.
        static let cardRadius: CGFloat = 10
        /// Round buttons: the library's bar, the develop page's actions.
        static let roundButton: CGFloat = 44
        /// The Mac develop page's picture bar — its circles, and the Export capsule's height (the owner,
        /// 2026-10-26: in full screen the row "touches the top edge of the display" and wanted smaller).
        /// One number moves every interface scale, which multiplies the whole page (`InterfaceScale`) —
        /// 80, 100, 120 and 150 % all draw it 36 × f. 44 → 36; the row stays 44 pt tall because the
        /// bar's back button is, so the 36 pt discs sit 4 pt inside it.
        static let barRound: CGFloat = 36
        /// The capsule action button: Export, Next, Done.
        static let capsuleHeight: CGFloat = 44
        /// A hairline.
        static let rule: CGFloat = 1
        /// The picture on the develop page and the library's top frame: 3:2 at
        /// the drawing's width.
        static let canvasAspect: CGFloat = 393.0 / 262.0
        /// The library grid.
        static let gridGap: CGFloat = 2
        static let gridColumns = 3
    }
}

extension Theme {
    /// a token whose value is `dark` in Dark
    /// Mode and `light` in Light Mode (浅色模式, `AppAppearance`), resolved where it is drawn, by the traits
    /// it is drawn with.
    static func tone(dark: UInt32, light: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .light ? light : dark)
        })
    }

    /// a surface that **follows the page's
    /// ground** chosen in Settings › Appearance (`AppBackground`): `dark` and `light` are its values on the
    /// default grounds, and on a chosen ground it is derived from them (`AppBackground.derive`), so the
    /// panel, card, plot, rule and wall keep their places around any ground. At the default ground,
    /// exactly `tone`.
    static func ground(dark: UInt32, light: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            _ = traits[AppGroundTrait.self]     // a chosen ground's change is a change of these traits
            let isLight = traits.userInterfaceStyle == .light
            let standard = isLight ? AppBackground.lightDefault : AppBackground.darkDefault
            let token = isLight ? light : dark
            return UIColor(hex: AppBackground.derive(token, standard: standard, ground: AppBackground.ground(light: isLight),
                                                     light: isLight))
        })
    }
}

extension UIColor {
    /// `0xRRGGBB`, sRGB, as `Color(hex:)`.
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    /// `0xRRGGBB`, sRGB.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    /// `"#rrggbb"`, as the stock catalogue stores a swatch. Falls back to the
    /// card colour, which is visibly "no swatch" rather than a wrong one.
    init(hexString: String) {
        var s = hexString.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if let v = UInt32(s, radix: 16), s.count == 6 { self.init(hex: v) } else { self = Theme.card }
    }

    /// A point on the line between two colours, in sRGB, as `gen.lerp_hex`.
    static func lerp(_ a: UInt32, _ b: UInt32, _ u: Double) -> Color {
        let t = min(max(u, 0), 1)
        func ch(_ shift: UInt32) -> Double {
            let x = Double((a >> shift) & 0xFF), y = Double((b >> shift) & 0xFF)
            return (x + (y - x) * t) / 255
        }
        return Color(.sRGB, red: ch(16), green: ch(8), blue: ch(0), opacity: 1)
    }
}

extension View {
    /// The desktop's rule for a control that cannot be used.
    func rowEnabled(_ enabled: Bool) -> some View {
        opacity(enabled ? 1 : Theme.disabledOpacity).allowsHitTesting(enabled)
    }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
struct AuroraBackground: View {
    /// What the light gradient lies on, and how strongly (read by `tools/aurora_contrast_selftest.py`).
    static let lightBase: UInt32 = 0xFBF8FE
    static let lightStrength = 0.5
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @AppStorage(AppBackground.lightKey) private var lightGround = ""
    @AppStorage(AppBackground.darkKey) private var darkGround = ""

    var body: some View {
        GeometryReader { geo in
            let radius = max(geo.size.width, geo.size.height)
            ZStack {
                Theme.background
                if !reduceTransparency && (scheme == .light ? lightGround : darkGround).isEmpty {
                    if scheme == .light {
                        // Morning light, not a wallpaper: the four stops at half strength over #FBF8FE.
                        Color(hex: Self.lightBase)
                        LinearGradient(stops: [
                            .init(color: Color(hex: 0xFFE3E8), location: 0),
                            .init(color: Color(hex: 0xE7D6FF), location: 0.4),
                            .init(color: Color(hex: 0xC6CFFF), location: 0.7),
                            .init(color: Color(hex: 0x8EB7FF), location: 1)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .opacity(Self.lightStrength)
                        RadialGradient(colors: [.white.opacity(0.35), .clear], center: .center,
                                       startRadius: 0, endRadius: radius * 0.57)
                    } else {
                        RadialGradient(colors: [Color(hex: 0xE7D6FF).opacity(0.15), .clear],
                                       center: .topLeading, startRadius: 0, endRadius: radius * 0.78)
                        RadialGradient(colors: [Theme.accentFill.opacity(0.16), .clear],
                                       center: .bottomTrailing, startRadius: 0, endRadius: radius * 0.7)
                    }
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct PadGlass<Surface: Shape>: ViewModifier {
    let shape: Surface
    let interactive: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        Group {
            if reduceTransparency {
                content.background(Theme.glassFallback, in: shape)
            } else if #available(iOS 26.0, *) {
                content.glassEffect(.regular.interactive(interactive), in: shape)
                    .background(scheme == .light ? Theme.panel.opacity(0.55) : Color.clear, in: shape)
            } else {
                content.background(.regularMaterial, in: shape)
            }
        }
        .overlay {
            if contrast == .increased || reduceTransparency {
                shape.stroke(contrast == .increased ? Theme.text.opacity(0.65) : Theme.rule, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    /// Apply to one floating control or to its group, with the content supplied before the effect.
    func padGlass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        modifier(PadGlass(shape: shape, interactive: interactive))
    }
}
#endif
