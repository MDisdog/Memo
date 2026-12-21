import AppKit
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Desktop Display Mode

enum DesktopDisplayMode: String, Codable, CaseIterable, Identifiable {
    case bubbles
    case stickies
    case stars

    var id: Self { self }

    var title: String {
        switch self {
        case .bubbles: "Bubbles"
        case .stickies: "Stickies"
        case .stars: "Stars"
        }
    }

    var symbol: String {
        switch self {
        case .bubbles: "circle.circle"
        case .stickies: "square.text.square"
        case .stars: "sparkles"
        }
    }
}

// MARK: - Sticky Color Palette & Contrast Utilities

enum StickyColor {
    static let swatches: [BubbleColor.Swatch] = [
        BubbleColor.Swatch(hex: "#FFF3A1", name: "Butter Yellow"),
        BubbleColor.Swatch(hex: "#C9F2D0", name: "Soft Mint"),
        BubbleColor.Swatch(hex: "#C5E5FF", name: "Sky Blue"),
        BubbleColor.Swatch(hex: "#FFD1DF", name: "Blush Pink"),
        BubbleColor.Swatch(hex: "#E2D4FF", name: "Lavender"),
        BubbleColor.Swatch(hex: "#FFE0C2", name: "Warm Peach"),
        BubbleColor.Swatch(hex: "#FAF6EE", name: "Ivory Paper"),
        BubbleColor.Swatch(hex: "#FFFFFF", name: "Frost White"),
        BubbleColor.Swatch(hex: "#2C313A", name: "Slate Charcoal"),
        BubbleColor.Swatch(hex: "#1B1E24", name: "Midnight Ink")
    ]

    static let defaultHex = "#FFF3A1"
    static let darkInkHex = "#1C1E22"
    static let lightInkHex = "#FFFFFF"

    /// WCAG sRGB relative luminance in `0...1`.
    static func relativeLuminance(of raw: String?) -> Double {
        guard let c = BubbleColor.rgbComponents(raw) ?? BubbleColor.rgbComponents(defaultHex) else {
            return 0.9
        }
        func linearize(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(c.red) + 0.7152 * linearize(c.green) + 0.0722 * linearize(c.blue)
    }

    static func isLight(_ raw: String?) -> Bool {
        relativeLuminance(of: raw) > 0.48
    }

    static func resolvedInkHex(backgroundHex: String, mode: StickyInkMode, customHex: String) -> String {
        switch mode {
        case .auto:
            return isLight(backgroundHex) ? darkInkHex : lightInkHex
        case .dark:
            return darkInkHex
        case .light:
            return lightInkHex
        case .custom:
            return BubbleColor.normalize(customHex) ?? darkInkHex
        }
    }

    static func resolvedInkColor(backgroundHex: String, mode: StickyInkMode, customHex: String) -> Color {
        BubbleColor.color(resolvedInkHex(backgroundHex: backgroundHex, mode: mode, customHex: customHex))
    }

    static func resolvedInkNSColor(backgroundHex: String, mode: StickyInkMode, customHex: String) -> NSColor {
        BubbleColor.nsColor(resolvedInkHex(backgroundHex: backgroundHex, mode: mode, customHex: customHex))
    }

    static func headerColor(for raw: String?) -> Color {
        guard let c = BubbleColor.rgbComponents(raw) ?? BubbleColor.rgbComponents(defaultHex) else {
            return Color(.sRGB, red: 0.90, green: 0.85, blue: 0.56, opacity: 1.0)
        }
        if isLight(raw) {
            return Color(.sRGB, red: c.red * 0.90, green: c.green * 0.90, blue: c.blue * 0.90, opacity: 1.0)
        } else {
            return Color(
                .sRGB,
                red: c.red + (1.0 - c.red) * 0.12,
                green: c.green + (1.0 - c.green) * 0.12,
                blue: c.blue + (1.0 - c.blue) * 0.12,
                opacity: 1.0
            )
        }
    }

    static func displayName(for raw: String?) -> String {
        guard let normalized = BubbleColor.normalize(raw) else { return "Default" }
        return swatches.first { $0.hex == normalized }?.name
            ?? BubbleColor.swatches.first { $0.hex == normalized }?.name
            ?? normalized
    }
}

// MARK: - Sticky Customization Enums

enum StickySurfaceStyle: String, Codable, CaseIterable, Identifiable {
    case paper
    case frosted
    case translucent
    case minimal

    var id: Self { self }

    var title: String {
        switch self {
        case .paper: "Classic Paper"
        case .frosted: "Frosted Glass"
        case .translucent: "Translucent"
        case .minimal: "Minimal"
        }
    }

    var subtitle: String {
        switch self {
        case .paper: "Warm opaque note"
        case .frosted: "Soft desktop blur"
        case .translucent: "Clean tinted glass"
        case .minimal: "Ultra-clean card"
        }
    }

    var symbol: String {
        switch self {
        case .paper: "note.text"
        case .frosted: "aqi.medium"
        case .translucent: "square.on.square.dashed"
        case .minimal: "rectangle"
        }
    }
}

// MARK: - One-Click Sticky Presets

struct StickyPreset: Identifiable, Equatable {
    let id: String
    let name: String
    let colorHex: String
    let opacity: Double
    let surfaceStyle: StickySurfaceStyle
    let backdropBlurEnabled: Bool
    let showBorder: Bool
    let shadowStyle: StickyShadowStyle
    let cornerRadius: Double
    let fontStyle: StickyFontStyle
    let inkMode: StickyInkMode
    let headerStyle: StickyHeaderStyle
    let ruledLinesEnabled: Bool

    static let presets: [StickyPreset] = [
        StickyPreset(
            id: "classic-yellow",
            name: "Classic Yellow",
            colorHex: "#FFF3A1",
            opacity: 0.94,
            surfaceStyle: .paper,
            backdropBlurEnabled: true,
            showBorder: true,
            shadowStyle: .soft,
            cornerRadius: 8,
            fontStyle: .system,
            inkMode: .auto,
            headerStyle: .classic,
            ruledLinesEnabled: false
        ),
        StickyPreset(
            id: "frosted-glass",
            name: "Frosted Glass",
            colorHex: "#FFFFFF",
            opacity: 0.58,
            surfaceStyle: .frosted,
            backdropBlurEnabled: true,
            showBorder: true,
            shadowStyle: .soft,
            cornerRadius: 14,
            fontStyle: .system,
            inkMode: .auto,
            headerStyle: .subtle,
            ruledLinesEnabled: false
        ),
        StickyPreset(
            id: "dark-slate",
            name: "Dark Slate",
            colorHex: "#2C313A",
            opacity: 0.86,
            surfaceStyle: .frosted,
            backdropBlurEnabled: true,
            showBorder: true,
            shadowStyle: .elevated,
            cornerRadius: 12,
            fontStyle: .system,
            inkMode: .light,
            headerStyle: .subtle,
            ruledLinesEnabled: false
        ),
        StickyPreset(
            id: "notebook",
            name: "Notebook",
            colorHex: "#FAF6EE",
            opacity: 0.96,
            surfaceStyle: .paper,
            backdropBlurEnabled: false,
            showBorder: true,
            shadowStyle: .soft,
            cornerRadius: 6,
            fontStyle: .handwritten,
            inkMode: .dark,
            headerStyle: .classic,
            ruledLinesEnabled: true
        ),
        StickyPreset(
            id: "ghost-minimal",
            name: "Ghost Minimal",
            colorHex: "#FFFFFF",
            opacity: 0.28,
            surfaceStyle: .translucent,
            backdropBlurEnabled: true,
            showBorder: true,
            shadowStyle: .none,
            cornerRadius: 16,
            fontStyle: .rounded,
            inkMode: .auto,
            headerStyle: .hoverOnly,
            ruledLinesEnabled: false
        )
    ]

    func apply(to settings: inout StickySettings) {
        settings.defaultColorHex = colorHex
        settings.opacity = opacity
        settings.surfaceStyle = surfaceStyle
        settings.backdropBlurEnabled = backdropBlurEnabled
        settings.showBorder = showBorder
        settings.shadowStyle = shadowStyle
        settings.cornerRadius = cornerRadius
        settings.fontStyle = fontStyle
        settings.inkMode = inkMode
        settings.headerStyle = headerStyle
        settings.ruledLinesEnabled = ruledLinesEnabled
    }

    func matches(_ settings: StickySettings) -> Bool {
        BubbleColor.normalize(settings.defaultColorHex) == colorHex
            && abs(settings.opacity - opacity) < 0.02
            && settings.surfaceStyle == surfaceStyle
            && (surfaceStyle != .translucent || settings.backdropBlurEnabled == backdropBlurEnabled)
            && settings.showBorder == showBorder
            && settings.shadowStyle == shadowStyle
            && abs(settings.cornerRadius - cornerRadius) < 0.5
            && settings.fontStyle == fontStyle
            && settings.inkMode == inkMode
            && settings.headerStyle == headerStyle
            && settings.ruledLinesEnabled == ruledLinesEnabled
    }
}

enum StickyFontStyle: String, Codable, CaseIterable, Identifiable {
    case system
    case rounded
    case serif
    case monospaced
    case handwritten

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "System"
        case .rounded: "Rounded"
        case .serif: "Serif"
        case .monospaced: "Mono"
        case .handwritten: "Handwritten"
        }
    }

    func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        switch self {
        case .system:
            return .system(size: size, weight: weight, design: .default)
        case .rounded:
            return .system(size: size, weight: weight, design: .rounded)
        case .serif:
            return .system(size: size, weight: weight, design: .serif)
        case .monospaced:
            return .system(size: size, weight: weight, design: .monospaced)
        case .handwritten:
            let bold = (weight == .semibold || weight == .bold || weight == .heavy || weight == .black)
            let preferredName = bold ? "Noteworthy-Bold" : "Noteworthy-Light"
            if NSFont(name: preferredName, size: size) != nil {
                return .custom(preferredName, size: size)
            }
            return .system(size: size, weight: weight, design: .rounded)
        }
    }

    func nsFont(size: CGFloat, bold: Bool = false) -> NSFont {
        let weight: NSFont.Weight = bold ? .semibold : .regular
        switch self {
        case .system:
            return NSFont.systemFont(ofSize: size, weight: weight)
        case .rounded:
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            if let desc = base.fontDescriptor.withDesign(.rounded),
               let font = NSFont(descriptor: desc, size: size) {
                return font
            }
            return base
        case .serif:
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            if let desc = base.fontDescriptor.withDesign(.serif),
               let font = NSFont(descriptor: desc, size: size) {
                return font
            }
            return base
        case .monospaced:
            return NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        case .handwritten:
            let preferredName = bold ? "Noteworthy-Bold" : "Noteworthy-Light"
            if let font = NSFont(name: preferredName, size: size) {
                return font
            }
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            if let desc = base.fontDescriptor.withDesign(.rounded),
               let font = NSFont(descriptor: desc, size: size) {
                return font
            }
            return base
        }
    }
}

enum StickyInkMode: String, Codable, CaseIterable, Identifiable {
    case auto
    case dark
    case light
    case custom

    var id: Self { self }

    var title: String {
        switch self {
        case .auto: "Auto"
        case .dark: "Dark"
        case .light: "Light"
        case .custom: "Custom"
        }
    }
}

enum StickyHeaderStyle: String, Codable, CaseIterable, Identifiable {
    case classic
    case subtle
    case hoverOnly

    var id: Self { self }

    var title: String {
        switch self {
        case .classic: "Classic Strip"
        case .subtle: "Subtle"
        case .hoverOnly: "Auto-Hide"
        }
    }
}

enum StickyShadowStyle: String, Codable, CaseIterable, Identifiable {
    case none
    case soft
    case elevated

    var id: Self { self }

    var title: String {
        switch self {
        case .none: "None"
        case .soft: "Soft"
        case .elevated: "Elevated"
        }
    }
}

// MARK: - Global Sticky Settings

struct StickySettings: Codable, Equatable {
    var defaultColorHex: String = StickyColor.defaultHex
    var opacity: Double = 0.90
    var surfaceStyle: StickySurfaceStyle = .paper
    var backdropBlurEnabled: Bool = true
    var showBorder: Bool = true
    var shadowStyle: StickyShadowStyle = .soft
    var cornerRadius: Double = 10.0
    var defaultWidth: Double = 232.0
    var defaultHeight: Double = 196.0
    var fontStyle: StickyFontStyle = .system
    var fontSize: Double = 13.0
    var inkMode: StickyInkMode = .auto
    var customInkColorHex: String = StickyColor.darkInkHex
    var headerStyle: StickyHeaderStyle = .classic
    var ruledLinesEnabled: Bool = false
    var snapToEdgesEnabled: Bool = true
    var showNotes: Bool = true
    var showDueDate: Bool = true
    var showMetadata: Bool = true
    var showPriority: Bool = true
    var showCompleteButton: Bool = true

    static let `default` = StickySettings()
    static let opacityRange: ClosedRange<Double> = 0.10...1.00
    static let cornerRadiusRange: ClosedRange<Double> = 0.0...24.0
    static let widthRange: ClosedRange<Double> = 170.0...440.0
    static let heightRange: ClosedRange<Double> = 110.0...480.0
    static let fontSizeRange: ClosedRange<Double> = 11.0...24.0

    init() {}

    private enum CodingKeys: String, CodingKey {
        case defaultColorHex
        case opacity
        case surfaceStyle
        case backdropBlurEnabled
        case showBorder
        case shadowStyle
        case cornerRadius
        case defaultWidth
        case defaultHeight
        case fontStyle
        case fontSize
        case inkMode
        case customInkColorHex
        case headerStyle
        case ruledLinesEnabled
        case snapToEdgesEnabled
        case showNotes
        case showDueDate
        case showMetadata
        case showPriority
        case showCompleteButton
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let d = StickySettings()
        defaultColorHex = try container.decodeIfPresent(String.self, forKey: .defaultColorHex) ?? d.defaultColorHex
        opacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? d.opacity
        surfaceStyle = try container.decodeIfPresent(StickySurfaceStyle.self, forKey: .surfaceStyle) ?? d.surfaceStyle
        backdropBlurEnabled = try container.decodeIfPresent(Bool.self, forKey: .backdropBlurEnabled) ?? d.backdropBlurEnabled
        showBorder = try container.decodeIfPresent(Bool.self, forKey: .showBorder) ?? d.showBorder
        shadowStyle = try container.decodeIfPresent(StickyShadowStyle.self, forKey: .shadowStyle) ?? d.shadowStyle
        cornerRadius = try container.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? d.cornerRadius
        defaultWidth = try container.decodeIfPresent(Double.self, forKey: .defaultWidth) ?? d.defaultWidth
        defaultHeight = try container.decodeIfPresent(Double.self, forKey: .defaultHeight) ?? d.defaultHeight
        fontStyle = try container.decodeIfPresent(StickyFontStyle.self, forKey: .fontStyle) ?? d.fontStyle
        fontSize = try container.decodeIfPresent(Double.self, forKey: .fontSize) ?? d.fontSize
        inkMode = try container.decodeIfPresent(StickyInkMode.self, forKey: .inkMode) ?? d.inkMode
        customInkColorHex = try container.decodeIfPresent(String.self, forKey: .customInkColorHex) ?? d.customInkColorHex
        headerStyle = try container.decodeIfPresent(StickyHeaderStyle.self, forKey: .headerStyle) ?? d.headerStyle
        ruledLinesEnabled = try container.decodeIfPresent(Bool.self, forKey: .ruledLinesEnabled) ?? d.ruledLinesEnabled
        snapToEdgesEnabled = try container.decodeIfPresent(Bool.self, forKey: .snapToEdgesEnabled) ?? d.snapToEdgesEnabled
        showNotes = try container.decodeIfPresent(Bool.self, forKey: .showNotes) ?? d.showNotes
        showDueDate = try container.decodeIfPresent(Bool.self, forKey: .showDueDate) ?? d.showDueDate
        showMetadata = try container.decodeIfPresent(Bool.self, forKey: .showMetadata) ?? d.showMetadata
        showPriority = try container.decodeIfPresent(Bool.self, forKey: .showPriority) ?? d.showPriority
        showCompleteButton = try container.decodeIfPresent(Bool.self, forKey: .showCompleteButton) ?? d.showCompleteButton
    }

    var clamped: StickySettings {
        var copy = self
        copy.defaultColorHex = BubbleColor.normalize(defaultColorHex) ?? StickyColor.defaultHex
        copy.opacity = Self.clampDouble(opacity, to: Self.opacityRange, fallback: Self.default.opacity)
        copy.cornerRadius = Self.clampDouble(cornerRadius, to: Self.cornerRadiusRange, fallback: Self.default.cornerRadius)
        copy.defaultWidth = Self.clampDouble(defaultWidth, to: Self.widthRange, fallback: Self.default.defaultWidth)
        copy.defaultHeight = Self.clampDouble(defaultHeight, to: Self.heightRange, fallback: Self.default.defaultHeight)
        copy.fontSize = Self.clampDouble(fontSize, to: Self.fontSizeRange, fallback: Self.default.fontSize)
        copy.customInkColorHex = BubbleColor.normalize(customInkColorHex) ?? StickyColor.darkInkHex
        return copy
    }

    fileprivate static func clampDouble(_ value: Double, to range: ClosedRange<Double>, fallback: Double) -> Double {
        let valid = value.isFinite ? value : fallback
        return min(max(valid, range.lowerBound), range.upperBound)
    }
}

// MARK: - Per-Sticky State & Overrides

struct StickyNoteState: Codable, Equatable {
    var originX: Double?
    var originY: Double?
    var width: Double?
    var height: Double?

    var colorHex: String?
    var opacity: Double?
    var fontStyle: StickyFontStyle?
    var fontSize: Double?
    var surfaceStyle: StickySurfaceStyle?
    var inkMode: StickyInkMode?
    var customInkColorHex: String?
    var cornerRadius: Double?
    var ruledLinesEnabled: Bool?
    var floatAboveWindows: Bool?

    var isCollapsed: Bool = false
    var isLocked: Bool = false

    init() {}

    private enum CodingKeys: String, CodingKey {
        case originX, originY, width, height
        case colorHex, opacity, fontStyle, fontSize, surfaceStyle
        case inkMode, customInkColorHex, cornerRadius, ruledLinesEnabled, floatAboveWindows
        case isCollapsed, isLocked
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        originX = try container.decodeIfPresent(Double.self, forKey: .originX)
        originY = try container.decodeIfPresent(Double.self, forKey: .originY)
        width = try container.decodeIfPresent(Double.self, forKey: .width)
        height = try container.decodeIfPresent(Double.self, forKey: .height)
        colorHex = try container.decodeIfPresent(String.self, forKey: .colorHex)
        opacity = try container.decodeIfPresent(Double.self, forKey: .opacity)
        fontStyle = try container.decodeIfPresent(StickyFontStyle.self, forKey: .fontStyle)
        fontSize = try container.decodeIfPresent(Double.self, forKey: .fontSize)
        surfaceStyle = try container.decodeIfPresent(StickySurfaceStyle.self, forKey: .surfaceStyle)
        inkMode = try container.decodeIfPresent(StickyInkMode.self, forKey: .inkMode)
        customInkColorHex = try container.decodeIfPresent(String.self, forKey: .customInkColorHex)
        cornerRadius = try container.decodeIfPresent(Double.self, forKey: .cornerRadius)
        ruledLinesEnabled = try container.decodeIfPresent(Bool.self, forKey: .ruledLinesEnabled)
        floatAboveWindows = try container.decodeIfPresent(Bool.self, forKey: .floatAboveWindows)
        isCollapsed = try container.decodeIfPresent(Bool.self, forKey: .isCollapsed) ?? false
        isLocked = try container.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
    }

    var clamped: StickyNoteState {
        var copy = self
        if let x = originX, !x.isFinite { copy.originX = nil }
        if let y = originY, !y.isFinite { copy.originY = nil }
        if let w = width {
            copy.width = w.isFinite ? min(max(w, Double(StickyLayoutGeometry.minWidth)), Double(StickyLayoutGeometry.maxWidth)) : nil
        }
        if let h = height {
            copy.height = h.isFinite ? min(max(h, Double(StickyLayoutGeometry.minHeight)), Double(StickyLayoutGeometry.maxHeight)) : nil
        }
        if let colorHex {
            copy.colorHex = BubbleColor.normalize(colorHex)
        }
        if let opacity {
            copy.opacity = StickySettings.clampDouble(opacity, to: StickySettings.opacityRange, fallback: StickySettings.default.opacity)
        }
        if let fontSize {
            copy.fontSize = StickySettings.clampDouble(fontSize, to: StickySettings.fontSizeRange, fallback: StickySettings.default.fontSize)
        }
        if let customInkColorHex {
            copy.customInkColorHex = BubbleColor.normalize(customInkColorHex)
        }
        if let cornerRadius {
            copy.cornerRadius = StickySettings.clampDouble(cornerRadius, to: StickySettings.cornerRadiusRange, fallback: StickySettings.default.cornerRadius)
        }
        return copy
    }

    var hasVisualOverrides: Bool {
        colorHex != nil
            || opacity != nil
            || fontStyle != nil
            || fontSize != nil
            || surfaceStyle != nil
            || inkMode != nil
            || customInkColorHex != nil
            || cornerRadius != nil
            || ruledLinesEnabled != nil
            || floatAboveWindows != nil
            || isLocked
    }

    mutating func resetVisualOverrides() {
        colorHex = nil
        opacity = nil
        fontStyle = nil
        fontSize = nil
        surfaceStyle = nil
        inkMode = nil
        customInkColorHex = nil
        cornerRadius = nil
        ruledLinesEnabled = nil
        floatAboveWindows = nil
        isLocked = false
    }
}

// MARK: - Resolved Appearance

struct StickyResolvedAppearance: Equatable {
    let colorHex: String
    let opacity: Double
    let surfaceStyle: StickySurfaceStyle
    let backdropBlurEnabled: Bool
    let showBorder: Bool
    let shadowStyle: StickyShadowStyle
    let cornerRadius: Double
    let fontStyle: StickyFontStyle
    let fontSize: Double
    let inkMode: StickyInkMode
    let customInkColorHex: String
    let headerStyle: StickyHeaderStyle
    let ruledLinesEnabled: Bool
    let floatAboveWindows: Bool
    let showNotes: Bool
    let showDueDate: Bool
    let showMetadata: Bool
    let showPriority: Bool
    let showCompleteButton: Bool

    static func resolve(
        entry: Entry,
        settings: BubbleSettings,
        noteState: StickyNoteState
    ) -> StickyResolvedAppearance {
        let s = settings.sticky.clamped
        let n = noteState.clamped
        let resolvedColor = BubbleColor.normalize(n.colorHex)
            ?? BubbleColor.normalize(entry.bubbleColorHex)
            ?? s.defaultColorHex
        let resolvedSurface = n.surfaceStyle ?? s.surfaceStyle
        let blurEnabled = resolvedSurface == .frosted || (resolvedSurface == .translucent && s.backdropBlurEnabled)
        return StickyResolvedAppearance(
            colorHex: resolvedColor,
            opacity: n.opacity ?? s.opacity,
            surfaceStyle: resolvedSurface,
            backdropBlurEnabled: blurEnabled,
            showBorder: s.showBorder,
            shadowStyle: s.shadowStyle,
            cornerRadius: n.cornerRadius ?? s.cornerRadius,
            fontStyle: n.fontStyle ?? s.fontStyle,
            fontSize: n.fontSize ?? s.fontSize,
            inkMode: n.inkMode ?? s.inkMode,
            customInkColorHex: n.customInkColorHex ?? s.customInkColorHex,
            headerStyle: s.headerStyle,
            ruledLinesEnabled: n.ruledLinesEnabled ?? s.ruledLinesEnabled,
            floatAboveWindows: n.floatAboveWindows ?? settings.floatAboveWindows,
            showNotes: s.showNotes,
            showDueDate: s.showDueDate,
            showMetadata: s.showMetadata,
            showPriority: s.showPriority,
            showCompleteButton: s.showCompleteButton
        )
    }
}

// MARK: - Per-Sticky State Store

@MainActor
final class StickyStateStore: ObservableObject {
    @Published private(set) var states: [String: StickyNoteState] = [:]
    @Published var message: String?

    let storageURL: URL

    init(storageURL: URL? = nil) {
        let resolvedURL = storageURL ?? URL.applicationSupportDirectory
            .appending(path: "Memo", directoryHint: .isDirectory)
            .appending(path: "StickyNotes.json")
        self.storageURL = resolvedURL

        if let data = try? Data(contentsOf: resolvedURL),
           let decoded = try? JSONDecoder().decode([String: StickyNoteState].self, from: data) {
            self.states = decoded.mapValues(\.clamped)
        } else {
            self.states = [:]
        }
    }

    func state(for id: String) -> StickyNoteState {
        states[id] ?? StickyNoteState()
    }

    func update(_ id: String, _ transform: (inout StickyNoteState) -> Void) {
        var draft = state(for: id)
        transform(&draft)
        let sanitized = draft.clamped
        guard sanitized != state(for: id) else { return }
        states[id] = sanitized
        persist()
    }

    func setFrame(_ rect: CGRect, for id: String) {
        update(id) { state in
            state.originX = Double(rect.origin.x)
            state.originY = Double(rect.origin.y)
            state.width = Double(rect.size.width)
            if !state.isCollapsed {
                state.height = Double(rect.size.height)
            }
        }
    }

    func applyRearrangedLayout(_ placements: [StickyRearrangedPlacement]) {
        guard !placements.isEmpty else { return }
        var updated = states
        var changed = false
        for placement in placements {
            var draft = updated[placement.id] ?? StickyNoteState()
            draft.originX = Double(placement.frame.origin.x)
            draft.originY = Double(placement.frame.origin.y)
            draft.width = Double(placement.frame.size.width)
            draft.height = Double(placement.expandedHeight)
            let sanitized = draft.clamped
            if sanitized != (updated[placement.id] ?? StickyNoteState()) {
                updated[placement.id] = sanitized
                changed = true
            }
        }
        guard changed else { return }
        states = updated
        persist()
    }

    func resetVisualOverrides(for id: String) {
        guard states[id] != nil else { return }
        update(id) { $0.resetVisualOverrides() }
    }

    func resetAllVisualOverrides() {
        var changed = false
        var updated = states
        for (id, value) in updated where value.hasVisualOverrides {
            var copy = value
            copy.resetVisualOverrides()
            updated[id] = copy
            changed = true
        }
        guard changed else { return }
        states = updated
        persist()
    }

    var hasAnyVisualOverrides: Bool {
        states.values.contains(where: \.hasVisualOverrides)
    }

    var customizedStickyCount: Int {
        states.values.filter(\.hasVisualOverrides).count
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(
                at: storageURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(states).write(to: storageURL, options: .atomic)
            message = nil
        } catch {
            message = "Memo couldn’t save your sticky note layout. \(error.localizedDescription)"
        }
    }
}

enum StickyResizeEdge: Equatable {
    case left
    case right
    case bottom
    case bottomLeft
    case bottomRight
}

struct StickyRearrangedPlacement: Equatable {
    let id: String
    let frame: CGRect
    let expandedHeight: CGFloat
    let urgencyScore: Double
}

// MARK: - Sticky Layout & Snapping Geometry

enum StickyLayoutGeometry {
    static let shadowInset: CGFloat = 14.0
    static let collapsedHeight: CGFloat = 38.0
    static let minWidth: CGFloat = 160.0
    static let maxWidth: CGFloat = 640.0
    static let minHeight: CGFloat = 96.0
    static let maxHeight: CGFloat = 700.0
    static let edgeMargin: CGFloat = 16.0
    static let snapThreshold: CGFloat = 12.0
    static let dragStartThreshold: CGFloat = 3.5

    static func resolvedScreenBounds(
        for cardFrame: CGRect,
        screenFrames: [(frame: CGRect, visibleFrame: CGRect)],
        fallback: CGRect
    ) -> CGRect {
        let center = CGPoint(x: cardFrame.midX, y: cardFrame.midY)
        if let containing = screenFrames.first(where: { $0.frame.contains(center) }) {
            return containing.visibleFrame
        }
        var bestBounds: CGRect?
        var bestArea: CGFloat = 0
        for screen in screenFrames {
            let intersection = screen.visibleFrame.intersection(cardFrame)
            guard !intersection.isNull, !intersection.isEmpty else { continue }
            let area = intersection.width * intersection.height
            if area > bestArea {
                bestArea = area
                bestBounds = screen.visibleFrame
            }
        }
        return bestBounds ?? fallback
    }

    static func settledDropFrame(
        droppedFrame: CGRect,
        startFrame: CGRect,
        bounds: CGRect,
        otherFrames: [CGRect],
        isCollapsed: Bool,
        snapEnabled: Bool,
        optionBypass: Bool,
        minMoveDistance: CGFloat = 1.0,
        snapThreshold: CGFloat = 12.0,
        neighborProximity: CGFloat = 120.0
    ) -> (frame: CGRect, didMove: Bool, didSnap: Bool) {
        let moved = hypot(
            droppedFrame.origin.x - startFrame.origin.x,
            droppedFrame.origin.y - startFrame.origin.y
        )
        if moved < minMoveDistance {
            return (startFrame, false, false)
        }
        let clamped = clampedFrame(droppedFrame, in: bounds, isCollapsed: isCollapsed)
        guard snapEnabled && !optionBypass else {
            return (clamped, true, false)
        }
        let result = magneticSnappedOrigin(
            proposedOrigin: clamped.origin,
            size: clamped.size,
            bounds: bounds,
            otherFrames: otherFrames,
            activeSnapX: nil,
            activeSnapY: nil,
            engageThreshold: snapThreshold,
            releaseThreshold: snapThreshold,
            neighborProximity: neighborProximity
        )
        let finalFrame = clampedFrame(
            CGRect(origin: result.origin, size: clamped.size),
            in: bounds,
            isCollapsed: isCollapsed
        )
        let didSnap = (result.snappedX != nil || result.snappedY != nil)
        return (finalFrame, true, didSnap)
    }

    static func clampedFrame(_ rect: CGRect, in bounds: CGRect, isCollapsed: Bool) -> CGRect {
        let clampedW = min(max(rect.width, minWidth), min(maxWidth, max(bounds.width, minWidth)))
        let targetH: CGFloat = isCollapsed
            ? collapsedHeight
            : min(max(rect.height, minHeight), min(maxHeight, max(bounds.height, minHeight)))

        let minX = bounds.minX
        let maxX = max(minX, bounds.maxX - clampedW)
        let minY = bounds.minY
        let maxY = max(minY, bounds.maxY - targetH)

        let x = min(max(rect.origin.x, minX), maxX)
        let y = min(max(rect.origin.y, minY), maxY)
        return CGRect(x: x, y: y, width: clampedW, height: targetH)
    }

    /// Computes a resized sticky frame from the bottom-right corner while anchoring top-left (`minX`, `maxY`).
    /// `screenDelta` is raw Cocoa screen-coordinate displacement (`+x` right, `+y` up).
    /// Dragging down (`screenDelta.height < 0`) increases height; dragging up shrinks height.
    static func resizedFrame(
        from startFrame: CGRect,
        screenDelta: CGSize,
        bounds: CGRect
    ) -> CGRect {
        resizedFrame(from: startFrame, screenDelta: screenDelta, edge: .bottomRight, bounds: bounds)
    }

    /// Computes a resized sticky frame from the given edge or bottom corner while keeping the
    /// opposite horizontal edge and top edge (`maxY`) strictly anchored.
    static func resizedFrame(
        from startFrame: CGRect,
        screenDelta: CGSize,
        edge: StickyResizeEdge,
        bounds: CGRect
    ) -> CGRect {
        let newW: CGFloat
        let newMinX: CGFloat
        switch edge {
        case .right, .bottomRight:
            let maxW = min(maxWidth, max(minWidth, bounds.maxX - startFrame.minX))
            newW = min(max(startFrame.width + screenDelta.width, minWidth), maxW)
            newMinX = startFrame.minX
        case .left, .bottomLeft:
            let maxW = min(maxWidth, max(minWidth, startFrame.maxX - bounds.minX))
            newW = min(max(startFrame.width - screenDelta.width, minWidth), maxW)
            newMinX = startFrame.maxX - newW
        case .bottom:
            newW = startFrame.width
            newMinX = startFrame.minX
        }

        let newH: CGFloat
        let newMinY: CGFloat
        switch edge {
        case .bottom, .bottomLeft, .bottomRight:
            let maxH = min(maxHeight, max(minHeight, startFrame.maxY - bounds.minY))
            newH = min(max(startFrame.height - screenDelta.height, minHeight), maxH)
            newMinY = startFrame.maxY - newH
        case .left, .right:
            newH = startFrame.height
            newMinY = startFrame.minY
        }

        return CGRect(
            x: newMinX,
            y: newMinY,
            width: newW,
            height: newH
        )
    }

    /// Toggles collapse/expand while keeping the top edge (`maxY`) anchored.
    static func toggledCollapseFrame(
        currentFrame: CGRect,
        savedExpandedHeight: CGFloat,
        collapse: Bool,
        bounds: CGRect
    ) -> CGRect {
        let topY = currentFrame.maxY
        let targetH = collapse
            ? collapsedHeight
            : min(max(savedExpandedHeight, minHeight), maxHeight)
        let proposed = CGRect(
            x: currentFrame.origin.x,
            y: topY - targetH,
            width: currentFrame.width,
            height: targetH
        )
        return clampedFrame(proposed, in: bounds, isCollapsed: collapse)
    }

    struct StickyMagneticSnapResult: Equatable {
        var origin: CGPoint
        var snappedX: CGFloat?
        var snappedY: CGFloat?
    }

    /// Proximity-filtered magnetic snapping with hysteresis so nearby edges & neighboring
    /// stickies gently engage without catching across the screen or jittering at thresholds.
    static func magneticSnappedOrigin(
        proposedOrigin: CGPoint,
        size: CGSize,
        bounds: CGRect,
        otherFrames: [CGRect],
        activeSnapX: CGFloat?,
        activeSnapY: CGFloat?,
        engageThreshold: CGFloat = 9.0,
        releaseThreshold: CGFloat = 13.0,
        neighborProximity: CGFloat = 140.0
    ) -> StickyMagneticSnapResult {
        var xTargets: [CGFloat] = [
            bounds.minX + edgeMargin,
            bounds.maxX - edgeMargin - size.width
        ]
        for other in otherFrames {
            let verticallyClose = (proposedOrigin.y + size.height >= other.minY - neighborProximity)
                && (proposedOrigin.y <= other.maxY + neighborProximity)
            guard verticallyClose else { continue }
            xTargets.append(other.minX)
            xTargets.append(other.maxX - size.width)
            xTargets.append(other.maxX + 12.0)
            xTargets.append(other.minX - 12.0 - size.width)
        }

        var yTargets: [CGFloat] = [
            bounds.minY + edgeMargin,
            bounds.maxY - edgeMargin - size.height
        ]
        for other in otherFrames {
            let horizontallyClose = (proposedOrigin.x + size.width >= other.minX - neighborProximity)
                && (proposedOrigin.x <= other.maxX + neighborProximity)
            guard horizontallyClose else { continue }
            yTargets.append(other.minY)
            yTargets.append(other.maxY - size.height)
            yTargets.append(other.maxY + 12.0)
            yTargets.append(other.minY - 12.0 - size.height)
        }

        let minX = bounds.minX
        let maxX = max(minX, bounds.maxX - size.width)
        let minY = bounds.minY
        let maxY = max(minY, bounds.maxY - size.height)

        let resX = resolveSnapAxis(
            proposed: proposedOrigin.x,
            targets: xTargets,
            activeSnap: activeSnapX,
            engageThreshold: engageThreshold,
            releaseThreshold: releaseThreshold,
            minCoord: minX,
            maxCoord: maxX
        )
        let resY = resolveSnapAxis(
            proposed: proposedOrigin.y,
            targets: yTargets,
            activeSnap: activeSnapY,
            engageThreshold: engageThreshold,
            releaseThreshold: releaseThreshold,
            minCoord: minY,
            maxCoord: maxY
        )

        return StickyMagneticSnapResult(
            origin: CGPoint(x: resX.coord, y: resY.coord),
            snappedX: resX.snapped,
            snappedY: resY.snapped
        )
    }

    private static func resolveSnapAxis(
        proposed: CGFloat,
        targets: [CGFloat],
        activeSnap: CGFloat?,
        engageThreshold: CGFloat,
        releaseThreshold: CGFloat,
        minCoord: CGFloat,
        maxCoord: CGFloat
    ) -> (coord: CGFloat, snapped: CGFloat?) {
        var nearestTarget = proposed
        var nearestDist = engageThreshold + 1.0
        for rawTarget in targets {
            let clampedTarget = min(max(rawTarget, minCoord), maxCoord)
            let d = abs(proposed - clampedTarget)
            if d < nearestDist {
                nearestDist = d
                nearestTarget = clampedTarget
            }
        }

        var chosen = proposed
        var nextSnap: CGFloat? = nil

        if let active = activeSnap {
            let clampedActive = min(max(active, minCoord), maxCoord)
            let activeDist = abs(proposed - clampedActive)
            if activeDist <= releaseThreshold {
                if nearestDist < engageThreshold && nearestDist + 0.5 < activeDist {
                    chosen = nearestTarget
                    nextSnap = nearestTarget
                } else {
                    chosen = clampedActive
                    nextSnap = clampedActive
                }
            } else if nearestDist <= engageThreshold {
                chosen = nearestTarget
                nextSnap = nearestTarget
            }
        } else if nearestDist <= engageThreshold {
            chosen = nearestTarget
            nextSnap = nearestTarget
        }

        return (min(max(chosen, minCoord), maxCoord), nextSnap)
    }

    static func snappedOrigin(
        proposedOrigin: CGPoint,
        size: CGSize,
        bounds: CGRect,
        otherFrames: [CGRect],
        threshold: CGFloat = snapThreshold
    ) -> CGPoint {
        var bestX = proposedOrigin.x
        var bestDistX = threshold + 1.0

        var xTargets: [CGFloat] = [
            bounds.minX + edgeMargin,
            bounds.maxX - edgeMargin - size.width
        ]
        for other in otherFrames {
            xTargets.append(other.minX)
            xTargets.append(other.maxX - size.width)
            xTargets.append(other.maxX + 12.0)
            xTargets.append(other.minX - 12.0 - size.width)
        }
        for target in xTargets {
            let d = abs(proposedOrigin.x - target)
            if d < bestDistX {
                bestDistX = d
                bestX = target
            }
        }

        var bestY = proposedOrigin.y
        var bestDistY = threshold + 1.0

        var yTargets: [CGFloat] = [
            bounds.minY + edgeMargin,
            bounds.maxY - edgeMargin - size.height
        ]
        for other in otherFrames {
            yTargets.append(other.minY)
            yTargets.append(other.maxY - size.height)
            yTargets.append(other.maxY + 12.0)
            yTargets.append(other.minY - 12.0 - size.height)
        }
        for target in yTargets {
            let d = abs(proposedOrigin.y - target)
            if d < bestDistY {
                bestDistY = d
                bestY = target
            }
        }

        let minX = bounds.minX
        let maxX = max(minX, bounds.maxX - size.width)
        let minY = bounds.minY
        let maxY = max(minY, bounds.maxY - size.height)

        return CGPoint(
            x: min(max(bestX, minX), maxX),
            y: min(max(bestY, minY), maxY)
        )
    }

    /// Places stickies in neat top-right columns (spacing 14 pt), avoiding existing frames.
    static func defaultCascadeFrame(
        index: Int,
        size: CGSize,
        bounds: CGRect,
        existingFrames: [CGRect]
    ) -> CGRect {
        let gap: CGFloat = 14.0
        let margin = edgeMargin
        let w = min(max(size.width, minWidth), max(bounds.width - margin * 2, minWidth))
        let h = min(max(size.height, minHeight), max(bounds.height - margin * 2, minHeight))

        let usableHeight = max(h, bounds.height - margin * 2)
        let rowsPerColumn = max(1, Int((usableHeight + gap) / (h + gap)))
        let usableWidth = max(w, bounds.width - margin * 2)
        let maxCols = max(1, Int((usableWidth + gap) / (w + gap)))

        func candidateFrame(slot: Int) -> CGRect {
            let col = (slot / rowsPerColumn) % maxCols
            let row = slot % rowsPerColumn
            let cascadeCycle = slot / (rowsPerColumn * maxCols)
            let offset = CGFloat(cascadeCycle) * 18.0
            let x = bounds.maxX - margin - w - CGFloat(col) * (w + gap) - offset
            let y = bounds.maxY - margin - h - CGFloat(row) * (h + gap) - offset
            return clampedFrame(CGRect(x: x, y: y, width: w, height: h), in: bounds, isCollapsed: false)
        }

        for offset in 0..<(maxCols * rowsPerColumn + 12) {
            let rect = candidateFrame(slot: index + offset)
            let overlaps = existingFrames.contains { $0.insetBy(dx: -4, dy: -4).intersects(rect) }
            if !overlaps {
                return rect
            }
        }
        return candidateFrame(slot: index)
    }

    // MARK: Priority & Deadline Rearrange Engine

    static func urgencyScore(for entry: Entry, now: Date = .now) -> Double {
        let priorityWeight: Double = entry.effectivePriority == .high ? 0.42 : 0.0
        let deadlineWeight: Double
        if let days = BubbleSizing.daysRemaining(for: entry, now: now) {
            if days < 0 {
                deadlineWeight = 0.53 + min(-days, 7.0) / 7.0 * 0.05
            } else if days == 0 {
                deadlineWeight = 0.53
            } else if days <= 1 {
                deadlineWeight = 0.53 - days * 0.08
            } else if days <= 3 {
                deadlineWeight = 0.45 - ((days - 1.0) / 2.0) * 0.11
            } else if days <= 7 {
                deadlineWeight = 0.34 - ((days - 3.0) / 4.0) * 0.14
            } else if days <= 14 {
                deadlineWeight = 0.20 - ((days - 7.0) / 7.0) * 0.09
            } else if days <= 30 {
                deadlineWeight = 0.11 - ((days - 14.0) / 16.0) * 0.06
            } else {
                deadlineWeight = max(0.02, 0.05 - ((days - 30.0) / 60.0) * 0.03)
            }
        } else {
            deadlineWeight = 0.0
        }
        return min(max(priorityWeight + deadlineWeight, 0.0), 1.0)
    }

    static func rearrangeOrder(_ a: Entry, _ b: Entry, now: Date = .now) -> Bool {
        let scoreA = urgencyScore(for: a, now: now)
        let scoreB = urgencyScore(for: b, now: now)
        if abs(scoreA - scoreB) > 1e-6 {
            return scoreA > scoreB
        }
        if a.effectivePriority != b.effectivePriority {
            return a.effectivePriority == .high
        }
        let daysA = BubbleSizing.daysRemaining(for: a, now: now)
        let daysB = BubbleSizing.daysRemaining(for: b, now: now)
        switch (daysA, daysB) {
        case (.some, .none):
            return true
        case (.none, .some):
            return false
        case let (.some(dA), .some(dB)) where abs(dA - dB) > 1e-6:
            return dA < dB
        default:
            break
        }
        if a.time.isEmpty != b.time.isEmpty {
            return !a.time.isEmpty
        }
        if a.time != b.time {
            return a.time < b.time
        }
        let titleCompare = a.title.localizedStandardCompare(b.title)
        if titleCompare != .orderedSame {
            return titleCompare == .orderedAscending
        }
        return a.id < b.id
    }

    static func targetSize(
        for entry: Entry,
        settings: StickySettings,
        densityScale: CGFloat = 1.0,
        now: Date = .now
    ) -> CGSize {
        let s = settings.clamped
        let score = CGFloat(urgencyScore(for: entry, now: now))
        let widthScale: CGFloat = 0.82 + 0.46 * score
        let heightScale: CGFloat = 0.78 + 0.54 * score
        let rawW = CGFloat(s.defaultWidth) * widthScale * densityScale
        let rawH = CGFloat(s.defaultHeight) * heightScale * densityScale
        let clampedW = min(max(rawW, minWidth), maxWidth).rounded()
        let clampedH = min(max(rawH, minHeight), maxHeight).rounded()
        return CGSize(width: clampedW, height: clampedH)
    }

    static func rearrangedLayout(
        entries: [Entry],
        states: [String: StickyNoteState],
        lockedFrames: [String: CGRect],
        settings: StickySettings,
        bounds: CGRect,
        now: Date = .now
    ) -> [StickyRearrangedPlacement] {
        let unlocked = entries
            .filter { states[$0.id]?.isLocked != true }
            .sorted { rearrangeOrder($0, $1, now: now) }
        guard !unlocked.isEmpty else { return [] }

        let obstacles: [CGRect] = lockedFrames.compactMap { id, frame in
            states[id]?.isLocked == true ? frame : nil
        }

        let gap: CGFloat = 14.0
        let margin = edgeMargin
        let usableMaxW = max(minWidth, bounds.width - margin * 2)
        let usableMaxH = max(minHeight, bounds.height - margin * 2)

        func firstBlockingObstacle(for rect: CGRect) -> CGRect? {
            let expanded = rect.insetBy(dx: -gap * 0.5, dy: -gap * 0.5)
            return obstacles.first { $0.intersects(expanded) }
        }

        func packColumns(densityScale: CGFloat) -> (placements: [StickyRearrangedPlacement], didOverflow: Bool) {
            var placements: [StickyRearrangedPlacement] = []
            placements.reserveCapacity(unlocked.count)

            var colRightX = bounds.maxX - margin
            var cursorY = bounds.maxY - margin
            var colMaxWidth: CGFloat = 0
            var columnHasItems = false
            var overflowCycle = 0
            var didOverflow = false

            func advanceColumn(for itemWidth: CGFloat) {
                let stepWidth = colMaxWidth > 0 ? colMaxWidth : itemWidth
                colRightX -= (stepWidth + gap)
                cursorY = bounds.maxY - margin
                colMaxWidth = 0
                columnHasItems = false
                if colRightX - itemWidth < bounds.minX + margin {
                    didOverflow = true
                    overflowCycle += 1
                    let offset = CGFloat(overflowCycle) * 18.0
                    colRightX = bounds.maxX - margin - offset
                    cursorY = bounds.maxY - margin - offset
                }
            }

            for entry in unlocked {
                let score = urgencyScore(for: entry, now: now)
                let rawSize = targetSize(for: entry, settings: settings, densityScale: densityScale, now: now)
                let size = CGSize(
                    width: min(rawSize.width, usableMaxW),
                    height: min(rawSize.height, usableMaxH)
                )
                let isCollapsed = states[entry.id]?.isCollapsed ?? false
                let displayH = isCollapsed ? collapsedHeight : size.height

                var candidate = CGRect(
                    x: colRightX - size.width,
                    y: cursorY - displayH,
                    width: size.width,
                    height: displayH
                )

                var shiftedPastObstacle = false
                var guardCount = 0
                let maxIterations = max(24, (obstacles.count + 2) * 8)

                while guardCount < maxIterations {
                    guardCount += 1
                    if let blocker = firstBlockingObstacle(for: candidate) {
                        let nextCursorY = min(cursorY, blocker.minY - gap)
                        if nextCursorY - displayH < bounds.minY + margin {
                            if didOverflow && overflowCycle > 2 {
                                break
                            }
                            advanceColumn(for: size.width)
                            shiftedPastObstacle = false
                            candidate = CGRect(
                                x: colRightX - size.width,
                                y: cursorY - displayH,
                                width: size.width,
                                height: displayH
                            )
                            continue
                        }
                        cursorY = nextCursorY
                        shiftedPastObstacle = true
                        candidate.origin.y = cursorY - displayH
                        continue
                    }

                    if candidate.minY < bounds.minY + margin && (columnHasItems || shiftedPastObstacle) {
                        advanceColumn(for: size.width)
                        shiftedPastObstacle = false
                        candidate = CGRect(
                            x: colRightX - size.width,
                            y: cursorY - displayH,
                            width: size.width,
                            height: displayH
                        )
                        continue
                    }

                    break
                }

                let finalRect = clampedFrame(candidate, in: bounds, isCollapsed: isCollapsed)
                placements.append(
                    StickyRearrangedPlacement(
                        id: entry.id,
                        frame: finalRect,
                        expandedHeight: size.height,
                        urgencyScore: score
                    )
                )
                colMaxWidth = max(colMaxWidth, finalRect.width)
                cursorY = finalRect.minY - gap
                columnHasItems = true
            }

            return (placements, didOverflow)
        }

        let scales: [CGFloat] = [1.0, 0.92, 0.84, 0.76, 0.70]
        var lastResult = packColumns(densityScale: scales[0])
        if !lastResult.didOverflow {
            return lastResult.placements
        }
        for scale in scales.dropFirst() {
            let result = packColumns(densityScale: scale)
            lastResult = result
            if !result.didOverflow {
                return result.placements
            }
        }
        return lastResult.placements
    }
}
