import AppKit
import Observation
import SwiftUI

/// Perch keeps one monochrome palette in both appearances: the same hues, with
/// lightness inverted for dark. The dark appearance is a designed night scale,
/// not a simple inversion: the canvas is blue-graphite at hue ~226°, and ink,
/// quiet text, and semantic colors are tuned against it for measured contrast
/// (body ink ≈ 11.4:1, quiet ≈ 4.7:1) so long night reads avoid halation. The
/// terminal shares the same canvas. Fills, strokes and elevation are independent
/// light/dark tokens, not one alpha shared by both appearances. Every value
/// resolves through a dynamic NSColor so AppKit text (cached attributed strings)
/// redraws correctly on appearance changes.
enum WorkbenchTheme {
    /// Primary reading ink: a neutral near-black in light (Qoder's weight; a blue
    /// slate reads lighter at the same value); dark is a soft blue-white held
    /// just below full brightness, which keeps CJK glyphs from blooming on the
    /// graphite canvas.
    static let inkNS = nsColor(light: (0.13, 0.13, 0.14), dark: (0.847, 0.855, 0.882))
    static let ink = Color(nsColor: inkNS)
    /// Monochrome accent: near-black in light, near-white in dark. The dark value
    /// sits one step above `ink`, so primary actions read as the brightest text
    /// tone in the room.
    static let accent = color(light: (0.16, 0.16, 0.17), dark: (0.910, 0.918, 0.941))
    /// De-emphasised ink for status lines and timestamps: neutral gray in light
    /// (≈ 5.1:1 on white); dark holds ≈ 4.7:1 on the canvas — legible, but
    /// clearly below body text.
    static let quietNS = nsColor(light: (0.43, 0.43, 0.45), dark: (0.520, 0.550, 0.610))
    static let quiet = Color(nsColor: quietNS)
    /// Content surfaces: white in light; dark is the palette's blue-graphite
    /// canvas (#1F2229) instead of the system's neutral gray — a designed dark
    /// reads intentional, not default. The canvas sits in the #1E–#26 range of
    /// reading-first dark themes (GitHub Dark Dimmed, ChatGPT): near-black is
    /// for media apps, long-form reading wants a softer ground. Sidebar and
    /// composer glass keep their system materials and are unaffected.
    static let contentBackgroundNS = nsColor(
        light: (1, 1, 1), dark: (0.122, 0.133, 0.161))
    static let contentBackground = Color(nsColor: contentBackgroundNS)
    /// Integrated right-column floating card surface: a calm cool-neutral off-white
    /// in light (#F7F8FA) and an elevated slate in dark (#262932), distinct from
    /// the main conversation canvas so the inspector reads as one cohesive floating card.
    static let inspectorCard = color(
        light: (0.969, 0.973, 0.980), dark: (0.149, 0.161, 0.196))
    /// Raised module card inside the inspector (such as the top Session Overview card):
    /// crisp white in light, one step lighter in dark.
    static let overviewCard = color(
        light: (1.0, 1.0, 1.0), dark: (0.180, 0.196, 0.235))
    /// The base beneath the window glass, at the reader's chosen intensity
    /// (Settings › 界面 › 窗口玻璃). Day and night share one setting.
    /// `airy`: a white underlay in light, the canvas's blue-graphite in dark, so
    /// the frame converges on the sheet; `standard` keeps just over half the
    /// desktop's contribution. `grounded`: the `groundedFrame` tone at higher strength,
    /// so the frame sits a step below the sheet whatever the wallpaper.
    static func glassUnderlay(_ intensity: WorkbenchGlassIntensity, style: WorkbenchSurfaceStyle) -> Color {
        switch style {
        case .airy:
            return Color(nsColor: nsColor(
                light: NSColor(white: 1, alpha: intensity.lightAlpha),
                dark: NSColor(srgbRed: 0.122, green: 0.133, blue: 0.161, alpha: intensity.darkAlpha)))
        case .grounded:
            return Color(nsColor: nsColor(
                light: NSColor(srgbRed: 0.910, green: 0.902, blue: 0.886, alpha: intensity.groundedLightAlpha),
                dark: NSColor(srgbRed: 0.071, green: 0.078, blue: 0.098, alpha: intensity.groundedDarkAlpha)))
        }
    }
    /// The grounded window frame, opaque: a warm stone in light (Qoder's frame
    /// measures #E7E5E4, about 9 L* below its white sheet) and a graphite one
    /// step below the canvas in dark, in the canvas's 226° hue. Reduce
    /// Transparency shows it in place of the glass.
    static let groundedFrame = color(light: (0.910, 0.902, 0.886), dark: (0.071, 0.078, 0.098))

    /// Glyph color atop the accent-colored primary action circle; dark echoes the
    /// canvas hue so the circle reads as a single molded piece.
    static let actionGlyphNS = nsColor(light: (1, 1, 1), dark: (0.106, 0.114, 0.141))
    static let actionGlyph = Color(nsColor: actionGlyphNS)

    /// The woodcut identity's own ink (Resources/Brand): warm umber on paper in
    /// light, paper cream on the canvas in dark — the app icon, inverted at
    /// night. Only the Perch mark wears it (new-session greeting, first-run
    /// empty state); it never carries status, and text stays on `ink`.
    static let brandInk = color(light: (0.188, 0.137, 0.102), dark: (0.980, 0.965, 0.937))

    /// Links in reply text; NSTextView resolves dynamic colors while drawing.
    /// DSH anchor blue (deepseek-500 light / deepseek-400 dark).
    static let link = nsColor(light: (65/255, 118/255, 230/255), dark: (122/255, 170/255, 255/255))

    /// Diff and hunk ink: in dark, each hue is lifted in lightness and slightly
    /// desaturated, keeping the three roles distinct without neon edges.
    static let diffHunk = nsColor(light: (0.42, 0.32, 0.62), dark: (0.720, 0.631, 0.890))
    static let diffAdded = nsColor(light: (0.12, 0.45, 0.29), dark: (0.357, 0.749, 0.529))
    static let diffRemoved = nsColor(light: (0.64, 0.22, 0.24), dark: (0.898, 0.518, 0.541))

    /// Inline process & live-work indicators. Running is told by motion (the
    /// sun arc, a breathing dot), not by hue, so it is a calm neutral; the one
    /// warm status color is reserved for `Status.attention`. See `Status`.
    static let statusMarkNS = nsColor(light: (0.25, 0.28, 0.35), dark: (0.730, 0.755, 0.815))
    static let statusRunningNS = nsColor(light: (0.42, 0.44, 0.50), dark: (0.600, 0.630, 0.700))
    static var statusSuccessNS: NSColor { Status.successNS }

    private static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private static func color(light: (Double, Double, Double),
                              dark: (Double, Double, Double)) -> Color {
        Color(nsColor: nsColor(light: light, dark: dark))
    }

    static func nsColor(light: (Double, Double, Double),
                        dark: (Double, Double, Double)) -> NSColor {
        NSColor(name: nil) { appearance in
            let c = isDark(appearance) ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        }
    }

    private static func nsColor(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            isDark(appearance) ? dark : light
        }
    }

    /// Inline-code chip fill in prose: an opaque neutral a step darker than the
    /// sheet, so `main` and hashes read as chips (Qoder). Opaque, because an alpha
    /// wash over the glass backdrop reads as a border-only bubble. Self-drawn (ReplyTextView),
    /// fill only: the fill alone carries the edge, so light sits a touch deeper.
    /// Dark values share the canvas's blue-graphite hue (~226°), one step lighter.
    static let inlineCodeTintNS = nsColor(light: (236/255, 237/255, 240/255), dark: (45/255, 49/255, 59/255))

    /// Code/mermaid/tool card surface (after DSH `--dsw-alias-markdown-code-block`).
    /// The cards draw no outline (2026-11-29, after MailX: borders belong to
    /// controls and standalone objects, not to regions), so the fill alone sets
    /// a card apart: light sits about 3 L* below the white sheet (GitHub's code
    /// ground), dark a recessed step about 4 L* below the canvas in its own
    /// blue-graphite hue, so code reads as set into the page, not a gray patch.
    static let replySurfaceNS = nsColor(light: (245/255, 246/255, 248/255), dark: (23/255, 26/255, 32/255))

    /// Code card banner strip (DSH `--dsw-alias-markdown-code-block-banner`):
    /// identical to the surface in light, a lighter strip in dark. The change of
    /// tone ends the banner; no rule is drawn under it.
    static let replyBannerNS = nsColor(light: (245/255, 246/255, 248/255), dark: (37/255, 40/255, 48/255))

    /// User message bubble: Qoder's flat neutral gray on the white sheet; the
    /// dark graphite stays a step above the dark canvas.
    static let userBubbleNS = nsColor(light: (243/255, 243/255, 244/255), dark: (42/255, 46/255, 55/255))

    /// A primary-ink wash with independent light/dark alphas. labelColor resolves
    /// inside the requested appearance; applying alpha outside it can freeze the
    /// system appearance in cached AppKit text and layers.
    static func washNS(light: Double, dark: Double) -> NSColor {
        NSColor(name: nil) { appearance in
            var wash = NSColor.labelColor
            appearance.performAsCurrentDrawingAppearance {
                wash = NSColor.labelColor.withAlphaComponent(isDark(appearance) ? dark : light)
            }
            return wash
        }
    }

    static func wash(light: Double, dark: Double) -> Color {
        Color(nsColor: washNS(light: light, dark: dark))
    }
}

extension WorkbenchTheme {
    /// Stable interface roles. Reading zoom changes prose, not navigation or controls.
    /// Titles and secondary labels share the body size; weight and color give hierarchy.
    /// Views never write a literal text size: `scripts/check-font-tokens.py` fails on
    /// one. SF Symbols keep their own optical sizes and may use literals.
    enum Typography {
        static let body: CGFloat = 14
        static let title: CGFloat = body
        static let secondary: CGFloat = body
        /// Compact controls and the live status line (pickers, sidebar sections).
        static let label: CGFloat = 13
        /// Time, counts, shortcuts and other auxiliary notes.
        static let caption: CGFloat = 12
        /// The floor for text: dense metadata under a name (paths, hints, counts
        /// in a filter strip). Nothing is set below it.
        static let meta: CGFloat = 11
        /// Page-level display sizes, outside the 14 / 12 interface ramp.
        enum Display {
            /// The title of an empty or all-done state.
            static let emptyTitle: CGFloat = 15
            /// Page titles: Workbench, a task group, an empty conversation.
            static let page: CGFloat = 26
            /// The new-session greeting.
            static let hero: CGFloat = 28
            /// Large dashboard counts.
            static let metric: CGFloat = 28
        }
    }
    /// PI composer-menus.css: compact rows, source rail and reasoning track.
    enum Composer {
        static let text: CGFloat = 12
        static let metadata: CGFloat = 11
        static let rowHeight: CGFloat = 28
        static let railWidth: CGFloat = 116
        static let paneMaximum: CGFloat = 264
        static let sliderHeight: CGFloat = 24
        static let motion = 0.2
        static let raised = WorkbenchTheme.color(light: (1, 1, 1), dark: (38/255, 41/255, 50/255))
        /// PI composer.css .composer-chip and tokens.css radius-md/text-xs-plus.
        enum Citation {
            static let cornerRadius: CGFloat = 12
            static let height: CGFloat = 20
            static let maximumWidth: CGFloat = 240
            static let textSize: CGFloat = 11.5
            static let fill = WorkbenchTheme.nsColor(
                light: NSColor(srgbRed: 26/255, green: 28/255, blue: 31/255, alpha: 0.08),
                dark: NSColor(white: 1, alpha: 0.08))
            static let text = WorkbenchTheme.nsColor(
                light: NSColor(srgbRed: 26/255, green: 28/255, blue: 31/255, alpha: 0.74),
                dark: NSColor(white: 1, alpha: 0.70))
            static let muted = WorkbenchTheme.nsColor(
                light: NSColor(srgbRed: 93/255, green: 93/255, blue: 93/255, alpha: 1),
                dark: NSColor(white: 1, alpha: 0.52))
        }
        /// PI's radius-2xs: model/source rows and the raised reasoning segment.
        enum CompactShape {
            static let cornerRadius: CGFloat = 6
        }
        /// PI's radius-xs: the reasoning range track.
        enum ThinkingTrackShape {
            static let cornerRadius: CGFloat = 8
        }
        static func contextLabel(_ tokens: Int) -> String {
            guard tokens > 0 else { return "—" }
            guard tokens >= 1000 else { return String(tokens) }
            let thousands = Double(tokens) / 1000
            let millions = (thousands * 10).rounded() / 10 >= 1000
            var value = String(format: millions ? "%.2f" : "%.1f", millions ? Double(tokens) / 1_000_000 : thousands)
            while value.hasSuffix("0") { value.removeLast() }
            if value.hasSuffix(".") { value.removeLast() }
            return value + (millions ? "M" : "K")
        }
    }
}

extension WorkbenchTheme {
    /// Shared by the window title and the conversation's reading controls.
    enum Reading {
        static let inset: CGFloat = 24
        /// A fixed breathing space above the scrolling reader, inside the sheet.
        static let topGutter: CGFloat = 12
        /// The reader's chosen body size; see `ReadingBodySize`.
        static var bodySize: CGFloat { ReadingBodySize.shared.value }
        /// The conversation's one type ramp at the current body size.
        static var scale: ReadingScale { ReadingScale(body: bodySize) }
        /// Conversation chrome outside Markdown prose: thoughts and questions,
        /// process rows and notices, and small counts and hints.
        static var secondarySize: CGFloat { scale.secondary }
        static var labelSize: CGFloat { scale.label }
        static var captionSize: CGFloat { scale.caption }
    }

    /// Sheets and dialogs share one outer padding.
    enum Dialog { static let padding: CGFloat = 24 }


}

extension WorkbenchTheme {
    /// Semantic status colors. One color says one thing:
    /// - running is told by motion (sun arc, breathing dot) in `statusRunningNS`;
    /// - `attention` (the only warm status) means the reader is needed: approvals,
    ///   questions, recoverable errors, offline or unsynced state;
    /// - `danger` is a hard failure or a deletion; `success` a finished result or
    ///   an addition; `unread` a new result (the link blue).
    /// The brand ink (`brandInk`) never acts as a status. Light values hold
    /// ≥ 4.5:1 on white for text (systemOrange is 2.2:1); dark values are lifted
    /// for the blue-graphite canvas. Views use these instead of `.orange`,
    /// `.red`, `.green` or `.blue`; `scripts/check-color-tokens.py` pins the rest.
    enum Status {
        static let attentionNS = nsColor(light: (0.69, 0.35, 0.0), dark: (0.960, 0.640, 0.300))
        static let attention = Color(nsColor: attentionNS)
        static let dangerNS = nsColor(light: (0.76, 0.20, 0.20), dark: (0.960, 0.500, 0.500))
        static let danger = Color(nsColor: dangerNS)
        static let successNS = nsColor(light: (0.08, 0.52, 0.30), dark: (0.360, 0.780, 0.530))
        static let success = Color(nsColor: successNS)
        static let unreadNS = WorkbenchTheme.link
        static let unread = Color(nsColor: unreadNS)
    }
}

extension WorkbenchTheme {
    /// The grounded sidebar selection (2026-11-29, after MailX's active
    /// navigation item): the selected row is filled with `accent`, and its title
    /// and glyphs take `actionGlyph`, the solid primary action's pairing —
    /// near-black with white in light, near-white with graphite in dark — so the
    /// open page or session is the one solid mark in the column. Airy keeps the
    /// neutral `Fill.selected` wash.
    enum Selection {
        static let fill = WorkbenchTheme.accent
        static let ink = WorkbenchTheme.actionGlyph
        /// Neutral glyphs on the fill: ⋯, archive, the running arc, offline.
        static let quietNS = onFill(0.62)
        static let quiet = Color(nsColor: quietNS)
        /// A glyph button's fill under the pointer, on the selected row.
        static let hover = Color(nsColor: onFill(0.16))
        /// The selected row while pressed.
        static let pressed = Color(nsColor: onFill(0.10))
        /// Status hues on the fill take the other appearance's tuning — the
        /// bright night values on the black row, the deep day values on the white
        /// one — so a dot or count keeps the contrast it was measured for.
        static let attention = Color(nsColor: opposite(WorkbenchTheme.Status.attentionNS))
        static let danger = Color(nsColor: opposite(WorkbenchTheme.Status.dangerNS))
        static let unread = Color(nsColor: opposite(WorkbenchTheme.Status.unreadNS))

        /// `color` as `appearance` draws it.
        private static func resolve(_ color: NSColor, in appearance: NSAppearance) -> NSColor {
            var resolved = color
            appearance.performAsCurrentDrawingAppearance { resolved = NSColor(cgColor: color.cgColor) ?? color }
            return resolved
        }

        private static func onFill(_ alpha: CGFloat) -> NSColor {
            NSColor(name: nil) { appearance in
                resolve(WorkbenchTheme.actionGlyphNS, in: appearance).withAlphaComponent(alpha)
            }
        }

        private static func opposite(_ color: NSColor) -> NSColor {
            NSColor(name: nil) { appearance in
                let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return NSAppearance(named: dark ? .aqua : .darkAqua).map { resolve(color, in: $0) } ?? color
            }
        }
    }
}

extension WorkbenchTheme {
    /// Row and control highlights on opaque surfaces: pressed > selected > hovered.
    /// Each token is a primary-ink wash with its own light/dark alpha: at night,
    /// separation comes from lighter surfaces, so the dark washes are a step
    /// stronger than the light ones. Keyboard selection is `selected`, so it never
    /// reads as a hover. Sidebar rows on the window glass use the same washes.
    enum Fill {
        static let hover = wash(light: 0.045, dark: 0.055)
        static let selected = wash(light: 0.08, dark: 0.10)
        static let pressed = wash(light: 0.11, dark: 0.14)
        /// A grouped, static surface behind content (cards, chips).
        static let surface = wash(light: 0.035, dark: 0.05)
    }
    enum Stroke {
        /// Hairline borders of panels and cards. At night the hairline carries
        /// more of the region separation than the shadow does, so it is stronger.
        static let hairline = wash(light: 0.12, dark: 0.18)
        /// AppKit layers (CALayer borders) resolve the same token as an NSColor.
        static let hairlineNS = washNS(light: 0.12, dark: 0.18)
        /// The edge of the frame's own surfaces: the reading sheet, the command
        /// line island, the composer and the sidebar's anchor cards. Grounded
        /// surfaces are told apart by tone, so the dark edge drops to half
        /// strength instead of drawing a bright outline (L* 31 on a 13 sheet);
        /// light keeps the Qoder-weight hairline.
        static func panelEdge(_ style: WorkbenchSurfaceStyle) -> Color {
            style == .grounded ? groundedPanelEdge : hairline
        }
        static func panelEdgeNS(_ style: WorkbenchSurfaceStyle) -> NSColor {
            style == .grounded ? groundedPanelEdgeNS : hairlineNS
        }
        private static let groundedPanelEdgeNS = washNS(light: 0.12, dark: 0.09)
        private static let groundedPanelEdge = Color(nsColor: groundedPanelEdgeNS)
    }
    enum Elevation {
        /// The reading sheet's contact shadow in the window's glass band.
        static func sheetShadowAlpha(dark: Bool) -> CGFloat { dark ? 0.36 : 0.13 }
        /// The reading sheet's shadow per surface style. Airy floats the sheet on
        /// a soft 16 pt blur; grounded rests it on the frame with a short contact
        /// shadow, the way a heavy slab sits on a desk.
        struct SheetShadow { let alpha: CGFloat; let blur: CGFloat; let drop: CGFloat }
        static func sheetShadow(dark: Bool, style: WorkbenchSurfaceStyle) -> SheetShadow {
            switch style {
            case .airy: return SheetShadow(alpha: sheetShadowAlpha(dark: dark), blur: 16, drop: 4)
            case .grounded: return SheetShadow(alpha: dark ? 0.32 : 0.09, blur: 4, drop: 1)
            }
        }
        /// Under the composer glass, so the input reads as the page's solid block.
        static let composerShadow = Color(nsColor: NSColor(name: nil) { appearance in
            NSColor.black.withAlphaComponent(
                appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0.32 : 0.07)
        })
        /// Floating-panel shadow color. Light separates with shadow; dark keeps
        /// only a soft contact shadow while hairlines mark the edges.
        static let panelShadow = NSColor(name: nil) { appearance in
            NSColor.black.withAlphaComponent(
                appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0.45 : 0.16)
        }
    }
    /// Corner radii of highlights and containers. Glass surfaces and reply blocks keep their own.
    enum Radius {
        static let row: CGFloat = 10
        static let chip: CGFloat = 5
        static let card: CGFloat = 12
        /// The composer's own radius (the message bubble is 20); contains the 36 pt send circle.
        static let composer: CGFloat = 18
        /// Floating glass controls (return-to-latest, selection bar, bookmarks).
        /// Frame panels use `framePanel(windowCorner:inset:)` instead.
        static let panel: CGFloat = 20
        /// The corner of a toolbar window on macOS 26 and later, used while the
        /// window reports none (full screen, or before the window exists).
        static let toolbarWindowCorner: CGFloat = 32

        /// The window frame's panels — conversation card, inspector and the
        /// narrow-window sidebar overlay — sit `inset` inside the window edge and
        /// share the window corner's center, as macOS concentric shapes do:
        /// R = window corner − inset, never tighter than `card`.
        static func framePanel(windowCorner: CGFloat, inset: CGFloat) -> CGFloat {
            max(card, (windowCorner > 0 ? windowCorner : toolbarWindowCorner) - inset)
        }
    }
}

/// Window-glass strength from Settings › 界面 › 窗口玻璃. One setting tunes both
/// appearances: the light underlay is white at the given alpha, the dark one the
/// canvas's blue-graphite. Higher alpha means calmer, more matte chrome.
enum WorkbenchGlassIntensity: String, CaseIterable, Identifiable {
    case clear
    case light
    case standard
    case muted

    static let defaultsKey = "perch.glassIntensity"
    var id: String { rawValue }

    var lightAlpha: Double {
        switch self {
        case .clear: return 0
        case .light: return 0.30
        case .standard: return 0.45
        case .muted: return 0.70
        }
    }
    var darkAlpha: Double {
        switch self {
        case .clear: return 0.55
        case .light: return 0.70
        case .standard: return 0.85
        case .muted: return 0.95
        }
    }
    /// Grounded strengths: the frame tone has to hold the frame a step below
    /// the sheet, so less of the desktop shows through at every level.
    var groundedLightAlpha: Double {
        switch self {
        case .clear: return 0.35
        case .light: return 0.55
        case .standard: return 0.75
        case .muted: return 0.90
        }
    }
    var groundedDarkAlpha: Double {
        switch self {
        case .clear: return 0.75
        case .light: return 0.85
        case .standard: return 0.92
        case .muted: return 0.97
        }
    }
    var title: LocalizedStringKey {
        switch self {
        case .clear: return "通透"
        case .light: return "轻透"
        case .standard: return "标准"
        case .muted: return "克制"
        }
    }
}

/// Surface treatment from Settings › 界面 › 界面质感 (2026-11-26, kept as a
/// switch while the two are compared on real windows). `grounded` sets the
/// window frame a tone below the sheet and lets tone, not hairlines and soft
/// shadows, separate regions: contact shadows, a quiet dark edge, a raised dark
/// composer, a solid stop action and anchor cards at the sidebar's ends.
/// `airy` is the earlier glass-white frame with floating shadows.
enum WorkbenchSurfaceStyle: String, CaseIterable, Identifiable {
    case grounded
    case airy

    static let defaultsKey = "perch.surfaceStyle"
    var id: String { rawValue }

    /// AppKit layers read the preference while drawing; SwiftUI views use @AppStorage.
    static var current: WorkbenchSurfaceStyle {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(WorkbenchSurfaceStyle.init(rawValue:)) ?? .grounded
    }

    var title: LocalizedStringKey {
        switch self {
        case .grounded: return "厚重"
        case .airy: return "轻盈"
        }
    }
}

/// Appearance override from settings; `system` leaves the scheme to macOS.
enum AppAppearance: String, CaseIterable, Identifiable {    case system
    case light
    case dark

    static let defaultsKey = "perch.appearance"
    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

/// The conversation body size the reader chose in Settings › 界面 › 正文字号 or
/// with View › 放大 / 缩小 / 实际大小 (⌘= ⌘− ⌘0). Observable: every SwiftUI body
/// that reads the reading scale re-renders when it changes, and native row caches
/// compare it before reusing prepared text.
@Observable final class ReadingBodySize {
    static let shared = ReadingBodySize()
    static let defaultsKey = "perch.reading.bodySize"
    /// Match the interface by default; retain any explicit reader preference.
    static let standard: CGFloat = WorkbenchTheme.Typography.body
    static let sizes: [CGFloat] = [14, 15, 16, 17, 18]

    private(set) var value: CGFloat

    private init() {
        let stored = CGFloat(UserDefaults.standard.double(forKey: Self.defaultsKey))
        value = Self.sizes.contains(stored) ? stored : Self.standard
    }

    var canIncrease: Bool { value < Self.sizes[Self.sizes.count - 1] }
    var canDecrease: Bool { value > Self.sizes[0] }

    /// Snaps to the nearest offered size and persists it.
    func set(_ size: CGFloat) {
        let nearest = Self.sizes.min { abs($0 - size) < abs($1 - size) } ?? Self.standard
        guard nearest != value else { return }
        value = nearest
        UserDefaults.standard.set(Double(nearest), forKey: Self.defaultsKey)
    }

    /// One offered size larger (+1) or smaller (−1).
    func step(_ direction: Int) {
        let index = Self.sizes.firstIndex(of: value) ?? Self.sizes.firstIndex(of: Self.standard) ?? 0
        set(Self.sizes[min(Self.sizes.count - 1, max(0, index + direction))])
    }
}

/// Reading roles follow the DSH markdown ladder (deepseek-harness 0.2.2, MIT;
/// see docs/2026-11-08-perch-dsh-prose/SOURCE-NOTES.md): the body size carries a
/// constant 10 pt leading (14/24 by default), headings step up through a real
/// ramp, and a secondary tier one step below the body carries thoughts, process
/// rows and tables. Line heights are size + constant leading, not a fixed ratio.
struct ReadingScale: Equatable {
    let body: CGFloat
    var unit: CGFloat { body / ReadingBodySize.standard }
    /// Body line height: 24 pt at the default size, growing one-for-one with it.
    var bodyLine: CGFloat { body + 10 }
    var heading1: CGFloat { body + 7 }
    var heading2: CGFloat { body + 5 }
    var heading3: CGFloat { body + 4 }
    /// Heading line heights keep DSH's constant leading per level.
    var heading1Line: CGFloat { body + 16 }
    var heading2Line: CGFloat { body + 14 }
    var heading3Line: CGFloat { body + 12 }
    /// Secondary tier: −1 through the default size, then −2 (14→13, 18→16).
    var secondary: CGFloat { min(body - 1, max(13, body - 2)) }
    /// Secondary text on a 20 pt line at the default size (13/20).
    var secondaryLine: CGFloat { secondary + 7 }
    var label: CGFloat { secondary }
    var caption: CGFloat { max(WorkbenchTheme.Typography.caption, body - 2) }
    /// Code blocks sit one tier below the body (11 pt by default, DSH's code
    /// setting default); inline code uses 0.875 em at its surrounding size.
    var code: CGFloat { max(11, body - 3) }
    /// Code line pitch: 19 pt at the default size.
    var codeLine: CGFloat { code + 8 }
    /// Preserve the default vertical rhythm; enlarge it with reading zoom.
    func spacing(_ points: CGFloat) -> CGFloat { (points * unit).rounded() }
}
