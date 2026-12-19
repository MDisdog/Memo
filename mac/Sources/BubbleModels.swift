import AppKit
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Bubble Color Palette & Hex Utilities

/// Canonical `#RRGGBB` color parsing and curated translucent glass tints
/// shared across desktop bubbles, settings, entry editor, and file validation.
enum BubbleColor {
    struct Swatch: Identifiable, Equatable {
        let hex: String
        let name: String
        var id: String { hex }
    }

    /// Luminous tints tuned for Apple Liquid Glass refraction on light and dark wallpapers.
    static let swatches: [Swatch] = [
        Swatch(hex: "#FFFFFF", name: "Liquid Clear"),
        Swatch(hex: "#5AC8FA", name: "Ice Cyan"),
        Swatch(hex: "#007AFF", name: "Ocean Blue"),
        Swatch(hex: "#5856D6", name: "Indigo"),
        Swatch(hex: "#AF52DE", name: "Amethyst"),
        Swatch(hex: "#FF2D55", name: "Rose"),
        Swatch(hex: "#FF6B4A", name: "Coral"),
        Swatch(hex: "#FF9F0A", name: "Amber"),
        Swatch(hex: "#30D158", name: "Emerald"),
        Swatch(hex: "#32ADE6", name: "Lagoon"),
        Swatch(hex: "#8E8E93", name: "Frost Silver")
    ]

    static var palette: [String] { swatches.map(\.hex) }
    static let defaultHex = "#FFFFFF"

    /// Returns `true` when the resolved color is pure crystal Liquid Clear (`#FFFFFF`).
    static func isClear(_ raw: String?) -> Bool {
        normalize(raw) == "#FFFFFF"
    }

    /// Normalizes `#rrggbb` or `rrggbb` into uppercase `#RRGGBB`, or returns `nil` if invalid.
    static func normalize(_ raw: String?) -> String? {
        guard var trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        if trimmed.hasPrefix("#") {
            trimmed.removeFirst()
        }
        guard trimmed.count == 6, trimmed.allSatisfy(\.isHexDigit) else {
            return nil
        }
        return "#" + trimmed.uppercased()
    }

    /// Used by `PlannerStore` corrupt-file validation: `nil` or valid 6-digit hex is accepted.
    static func isValidStored(_ raw: String?) -> Bool {
        raw == nil || normalize(raw) != nil
    }

    /// Extracts normalized sRGB components in `0...1`.
    static func rgbComponents(_ raw: String?) -> (red: Double, green: Double, blue: Double)? {
        guard let canonical = normalize(raw),
              let packed = UInt32(canonical.dropFirst(), radix: 16) else {
            return nil
        }
        let r = Double((packed >> 16) & 0xFF) / 255.0
        let g = Double((packed >> 8) & 0xFF) / 255.0
        let b = Double(packed & 0xFF) / 255.0
        return (r, g, b)
    }

    static func color(_ raw: String?, fallback: String = defaultHex) -> Color {
        guard let c = rgbComponents(raw) ?? rgbComponents(fallback) else {
            return Color(.sRGB, red: 1.0, green: 1.0, blue: 1.0, opacity: 1.0)
        }
        return Color(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: 1.0)
    }

    static func nsColor(_ raw: String?, fallback: String = defaultHex) -> NSColor {
        guard let c = rgbComponents(raw) ?? rgbComponents(fallback) else {
            return NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        }
        return NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1.0)
    }

    /// Converts a SwiftUI `Color` (from `ColorPicker`) into canonical `#RRGGBB`.
    static func hex(from color: Color) -> String? {
        guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let r = Int((min(max(srgb.redComponent, 0), 1) * 255.0).rounded())
        let g = Int((min(max(srgb.greenComponent, 0), 1) * 255.0).rounded())
        let b = Int((min(max(srgb.blueComponent, 0), 1) * 255.0).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    static func displayName(for raw: String?) -> String {
        guard let normalized = normalize(raw) else { return "Default" }
        return swatches.first { $0.hex == normalized }?.name ?? normalized
    }
}

// MARK: - Bubble Visible Fields Customization

/// Controls which metadata fields appear directly on the desktop bubble surface.
/// All optional details default to `false` so bubbles stay clean (task title only)
/// until short-clicked to open the locked detail card.
struct BubbleDisplayFields: Codable, Equatable {
    var showSubject: Bool = false
    var showDueDate: Bool = false
    var showPriority: Bool = false
    var showTags: Bool = false

    static let `default` = BubbleDisplayFields()

    init(
        showSubject: Bool = false,
        showDueDate: Bool = false,
        showPriority: Bool = false,
        showTags: Bool = false
    ) {
        self.showSubject = showSubject
        self.showDueDate = showDueDate
        self.showPriority = showPriority
        self.showTags = showTags
    }

    private enum CodingKeys: String, CodingKey {
        case showSubject
        case showDueDate
        case showPriority
        case showTags
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showSubject = try container.decodeIfPresent(Bool.self, forKey: .showSubject) ?? false
        showDueDate = try container.decodeIfPresent(Bool.self, forKey: .showDueDate) ?? false
        showPriority = try container.decodeIfPresent(Bool.self, forKey: .showPriority) ?? false
        showTags = try container.decodeIfPresent(Bool.self, forKey: .showTags) ?? false
    }
}

// MARK: - Bubble Detail Card Placement

enum BubbleCardPlacement {
    /// Computes an on-screen frame (`+y` up in Cocoa desktop coordinates) beside the inspected bubble,
    /// preferring right, then left, then below/above, and clamping strictly inside `bounds` with `margin`.
    static func cardFrame(
        bubbleCenter: CGPoint,
        bubbleRadius: CGFloat,
        cardSize: CGSize,
        bounds: CGRect,
        gap: CGFloat = 12.0,
        margin: CGFloat = 12.0
    ) -> CGRect {
        let safeRect = bounds.insetBy(dx: margin, dy: margin)
        let maxW = max(120.0, safeRect.width)
        let maxH = max(90.0, safeRect.height)
        let w = min(max(cardSize.width, 120.0), maxW)
        let h = min(max(cardSize.height, 90.0), maxH)

        let rightX = bubbleCenter.x + bubbleRadius + gap
        let leftX = bubbleCenter.x - bubbleRadius - gap - w

        let x: CGFloat
        var y: CGFloat

        if rightX + w <= safeRect.maxX {
            x = rightX
            y = bubbleCenter.y - h * 0.5
        } else if leftX >= safeRect.minX {
            x = leftX
            y = bubbleCenter.y - h * 0.5
        } else {
            let centeredX = bubbleCenter.x - w * 0.5
            x = min(max(centeredX, safeRect.minX), max(safeRect.minX, safeRect.maxX - w))
            let belowY = bubbleCenter.y - bubbleRadius - gap - h
            let aboveY = bubbleCenter.y + bubbleRadius + gap
            if belowY >= safeRect.minY {
                y = belowY
            } else if aboveY + h <= safeRect.maxY {
                y = aboveY
            } else {
                y = bubbleCenter.y - h * 0.5
            }
        }

        let clampedX = min(max(x, safeRect.minX), max(safeRect.minX, safeRect.maxX - w))
        let clampedY = min(max(y, safeRect.minY), max(safeRect.minY, safeRect.maxY - h))
        return CGRect(x: clampedX, y: clampedY, width: w, height: h)
    }
}

// MARK: - Global Desktop Bubble Settings

/// Global preferences for Desktop Bubbles, persisted separately from `Planner.json`
/// in `~/Library/Application Support/Memo/BubbleSettings.json`.
///
/// Every core feature toggle defaults to `true`.
struct BubbleSettings: Codable, Equatable {
    // Core feature toggles — all ON by default per specification
    var bubblesEnabled: Bool = true
    var displayMode: DesktopDisplayMode = .bubbles
    var edgeCohesionEnabled: Bool = true
    var deadlineGrowthEnabled: Bool = true
    var highPriorityLargerEnabled: Bool = true
    var physicsEnabled: Bool = true
    var gravityEnabled: Bool = true
    var preferVirtualTilt: Bool = false
    var woodenStickEnabled: Bool = true

    // Layering preference — desktop icon layer by default, optional float above windows
    var floatAboveWindows: Bool = false

    // Appearance customization
    var defaultColorHex: String = BubbleColor.defaultHex
    var opacity: Double = 0.20          // clamped to 0.05 ... 0.95
    var baseDiameter: Double = 104.0    // clamped to 72.0 ... 168.0
    var bubbleDisplay: BubbleDisplayFields = .default

    // Virtual 2D tilt vector in screen coordinates (+x right, +y up).
    // (0, 0) represents a level Mac resting flat (weightless until tilted).
    var virtualTiltX: Double = 0.0
    var virtualTiltY: Double = 0.0

    // Desktop Stickies mode preferences
    var sticky: StickySettings = .default

    // Star Mode preferences
    var star: StarSettings = .default

    static let `default` = BubbleSettings()
    static let opacityRange: ClosedRange<Double> = 0.05...0.95
    static let baseDiameterRange: ClosedRange<Double> = 72.0...168.0

    init() {}

    private enum CodingKeys: String, CodingKey {
        case bubblesEnabled
        case displayMode
        case edgeCohesionEnabled
        case deadlineGrowthEnabled
        case highPriorityLargerEnabled
        case physicsEnabled
        case gravityEnabled
        case preferVirtualTilt
        case woodenStickEnabled
        case floatAboveWindows
        case defaultColorHex
        case opacity
        case baseDiameter
        case bubbleDisplay
        case virtualTiltX
        case virtualTiltY
        case sticky
        case star
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let d = BubbleSettings()
        bubblesEnabled = try container.decodeIfPresent(Bool.self, forKey: .bubblesEnabled) ?? d.bubblesEnabled
        displayMode = try container.decodeIfPresent(DesktopDisplayMode.self, forKey: .displayMode) ?? d.displayMode
        edgeCohesionEnabled = try container.decodeIfPresent(Bool.self, forKey: .edgeCohesionEnabled) ?? d.edgeCohesionEnabled
        deadlineGrowthEnabled = try container.decodeIfPresent(Bool.self, forKey: .deadlineGrowthEnabled) ?? d.deadlineGrowthEnabled
        highPriorityLargerEnabled = try container.decodeIfPresent(Bool.self, forKey: .highPriorityLargerEnabled) ?? d.highPriorityLargerEnabled
        physicsEnabled = try container.decodeIfPresent(Bool.self, forKey: .physicsEnabled) ?? d.physicsEnabled
        gravityEnabled = try container.decodeIfPresent(Bool.self, forKey: .gravityEnabled) ?? d.gravityEnabled
        preferVirtualTilt = try container.decodeIfPresent(Bool.self, forKey: .preferVirtualTilt) ?? d.preferVirtualTilt
        woodenStickEnabled = try container.decodeIfPresent(Bool.self, forKey: .woodenStickEnabled) ?? d.woodenStickEnabled
        floatAboveWindows = try container.decodeIfPresent(Bool.self, forKey: .floatAboveWindows) ?? d.floatAboveWindows
        defaultColorHex = try container.decodeIfPresent(String.self, forKey: .defaultColorHex) ?? d.defaultColorHex
        opacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? d.opacity
        baseDiameter = try container.decodeIfPresent(Double.self, forKey: .baseDiameter) ?? d.baseDiameter
        bubbleDisplay = try container.decodeIfPresent(BubbleDisplayFields.self, forKey: .bubbleDisplay) ?? d.bubbleDisplay
        virtualTiltX = try container.decodeIfPresent(Double.self, forKey: .virtualTiltX) ?? d.virtualTiltX
        virtualTiltY = try container.decodeIfPresent(Double.self, forKey: .virtualTiltY) ?? d.virtualTiltY
        sticky = try container.decodeIfPresent(StickySettings.self, forKey: .sticky) ?? d.sticky
        star = try container.decodeIfPresent(StarSettings.self, forKey: .star) ?? d.star
    }

    /// Sanitizes all numeric and color fields into valid ranges.
    var clamped: BubbleSettings {
        var copy = self
        let rawOpacity = opacity.isFinite ? opacity : Self.default.opacity
        copy.opacity = min(max(rawOpacity, Self.opacityRange.lowerBound), Self.opacityRange.upperBound)

        let rawDiameter = baseDiameter.isFinite ? baseDiameter : Self.default.baseDiameter
        copy.baseDiameter = min(max(rawDiameter, Self.baseDiameterRange.lowerBound), Self.baseDiameterRange.upperBound)

        copy.defaultColorHex = BubbleColor.normalize(defaultColorHex) ?? BubbleColor.defaultHex

        var tx = virtualTiltX.isFinite ? virtualTiltX : 0.0
        var ty = virtualTiltY.isFinite ? virtualTiltY : 0.0
        let mag = hypot(tx, ty)
        if mag > 1.0 {
            tx /= mag
            ty /= mag
        } else if mag < 0.015 {
            tx = 0.0
            ty = 0.0
        }
        copy.virtualTiltX = tx
        copy.virtualTiltY = ty
        copy.sticky = sticky.clamped
        copy.star = star.clamped
        return copy
    }

    /// 2D gravity vector in screen coordinates (`+x` right, `+y` up) with magnitude in `0...1`.
    var virtualTiltVector: CGVector {
        let c = clamped
        return CGVector(dx: c.virtualTiltX, dy: c.virtualTiltY)
    }

    /// Tilt intensity in `0...1` (`0` when flat).
    var virtualTiltStrength: Double {
        let c = clamped
        return min(1.0, hypot(c.virtualTiltX, c.virtualTiltY))
    }

    /// Angle in screen coordinates (`0°` right, `90°` up, `180°` left, `270°` down), or `nil` when flat.
    var virtualTiltAngleDegrees: Double? {
        let c = clamped
        guard hypot(c.virtualTiltX, c.virtualTiltY) >= 0.015 else { return nil }
        var deg = atan2(c.virtualTiltY, c.virtualTiltX) * 180.0 / .pi
        if deg < 0 { deg += 360.0 }
        return deg
    }

    mutating func setVirtualTilt(dx: Double, dy: Double) {
        virtualTiltX = dx
        virtualTiltY = dy
        self = clamped
    }

    mutating func setVirtualTiltPolar(angleDegrees: Double, strength: Double) {
        let s = min(max(strength.isFinite ? strength : 0, 0), 1)
        guard s >= 0.015, angleDegrees.isFinite else {
            virtualTiltX = 0
            virtualTiltY = 0
            return
        }
        let rad = angleDegrees * .pi / 180.0
        virtualTiltX = cos(rad) * s
        virtualTiltY = sin(rad) * s
        self = clamped
    }
}

// MARK: - Settings Store

@MainActor
final class BubbleSettingsStore: ObservableObject {
    @Published private(set) var settings: BubbleSettings
    @Published var message: String?

    let storageURL: URL

    init(storageURL: URL? = nil) {
        let resolvedURL = storageURL ?? URL.applicationSupportDirectory
            .appending(path: "Memo", directoryHint: .isDirectory)
            .appending(path: "BubbleSettings.json")
        self.storageURL = resolvedURL

        if let data = try? Data(contentsOf: resolvedURL),
           let decoded = try? JSONDecoder().decode(BubbleSettings.self, from: data) {
            self.settings = decoded.clamped
        } else {
            self.settings = BubbleSettings.default
        }
    }

    func update(_ transform: (inout BubbleSettings) -> Void) {
        var draft = settings
        transform(&draft)
        let sanitized = draft.clamped
        guard sanitized != settings else { return }
        settings = sanitized
        persist()
    }

    func setDefaultColor(_ hex: String?) {
        guard let normalized = BubbleColor.normalize(hex) else { return }
        update { $0.defaultColorHex = normalized }
    }

    func setStickyDefaultColor(_ hex: String?) {
        guard let normalized = BubbleColor.normalize(hex) else { return }
        update { $0.sticky.defaultColorHex = normalized }
    }

    func reset() {
        let fresh = BubbleSettings.default
        guard settings != fresh else { return }
        settings = fresh
        persist()
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(
                at: storageURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(settings).write(to: storageURL, options: .atomic)
            message = nil
        } catch {
            message = "Memo couldn’t save your bubble settings. \(error.localizedDescription)"
        }
    }
}

// MARK: - Deterministic Deadline & Priority Sizing

enum BubbleSizing {
    static let minDiameter: CGFloat = 60.0
    static let maxDiameter: CGFloat = 230.0
    static let growthWindowDays: Double = 7.0
    static let distantFactor: Double = 1.00
    static let imminentFactor: Double = 1.38
    static let dueTodayFactor: Double = 1.42
    static let maxOverdueFactor: Double = 1.48
    static let highPriorityFactor: Double = 1.22

    /// Fractional days remaining until the entry is due.
    /// Entries with a specific clock time measure exact hours remaining;
    /// date-only entries measure calendar days from start of today.
    static func daysRemaining(for entry: Entry, now: Date = .now) -> Double? {
        guard let dueDay = entry.startsOn else { return nil }
        let calendar = DateText.calendar
        if let dueTime = DateText.parseTime(entry.time),
           let exactMoment = DateText.combine(day: dueDay, time: dueTime) {
            return exactMoment.timeIntervalSince(now) / 86_400.0
        }
        let startToday = calendar.startOfDay(for: now)
        let startDue = calendar.startOfDay(for: dueDay)
        if let wholeDays = calendar.dateComponents([.day], from: startToday, to: startDue).day {
            return Double(wholeDays)
        }
        return startDue.timeIntervalSince(startToday) / 86_400.0
    }

    /// Smooth deadline growth multiplier:
    /// - `>= 7` days out: `1.00×`
    /// - `7 -> 0` days out: smooth ease from `1.00×` to `1.38×`
    /// - `<= 0` (due today / overdue): `1.42×` rising gently up to `1.48×` when several days overdue.
    static func deadlineFactor(daysRemaining days: Double) -> Double {
        if days >= growthWindowDays {
            return distantFactor
        }
        if days > 0 {
            let progress = (growthWindowDays - days) / growthWindowDays
            return distantFactor + (imminentFactor - distantFactor) * progress
        }
        let overdueDays = min(max(-days, 0), 6.0)
        return min(maxOverdueFactor, dueTodayFactor + overdueDays * 0.01)
    }

    /// Computes final clamped diameter in points for a desktop bubble.
    static func diameter(for entry: Entry, settings: BubbleSettings, now: Date = .now) -> CGFloat {
        let clampedSettings = settings.clamped
        var size = clampedSettings.baseDiameter
        if clampedSettings.deadlineGrowthEnabled, let days = daysRemaining(for: entry, now: now) {
            size *= deadlineFactor(daysRemaining: days)
        }
        if clampedSettings.highPriorityLargerEnabled, entry.effectivePriority == .high {
            size *= highPriorityFactor
        }
        return min(max(CGFloat(size), minDiameter), maxDiameter)
    }
}
