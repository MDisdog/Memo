import CoreGraphics
import Foundation

// MARK: - Celestial Body Taxonomy (Ascending Real-World Mass Order)

/// Celestial body classes ordered strictly by ascending real-world astrophysical mass.
/// When a task uses Auto appearance in Star Mode, higher importance and closer/overdue
/// deadlines map to higher-mass classes.
enum CelestialBodyType: String, Codable, CaseIterable, Identifiable {
    case comet
    case rockyPlanet
    case gasGiant
    case brownDwarf
    case redDwarf
    case whiteDwarf
    case mainSequenceStar
    case neutronStar
    case redGiant
    case blueSupergiant
    case nebula
    case wormhole
    case blackHole

    var id: Self { self }

    var title: String {
        switch self {
        case .comet: "Comet"
        case .rockyPlanet: "Rocky Planet"
        case .gasGiant: "Gas Giant"
        case .brownDwarf: "Brown Dwarf"
        case .redDwarf: "Red Dwarf"
        case .whiteDwarf: "White Dwarf"
        case .mainSequenceStar: "Main-Sequence Star"
        case .neutronStar: "Neutron Star"
        case .redGiant: "Red Giant"
        case .blueSupergiant: "Blue Supergiant"
        case .nebula: "Nebula"
        case .wormhole: "Wormhole"
        case .blackHole: "Black Hole"
        }
    }

    var chineseName: String {
        switch self {
        case .comet: "彗星"
        case .rockyPlanet: "岩石行星"
        case .gasGiant: "气态巨行星"
        case .brownDwarf: "褐矮星"
        case .redDwarf: "红矮星"
        case .whiteDwarf: "白矮星"
        case .mainSequenceStar: "恒星"
        case .neutronStar: "中子星"
        case .redGiant: "红巨星"
        case .blueSupergiant: "蓝超巨星"
        case .nebula: "星云"
        case .wormhole: "虫洞"
        case .blackHole: "黑洞"
        }
    }

    var displayName: String {
        "\(title) · \(chineseName)"
    }

    /// Representative real-world mass expressed in solar masses (`M☉`).
    var realWorldMassSolar: Double {
        switch self {
        case .comet: 1e-15
        case .rockyPlanet: 3e-6
        case .gasGiant: 1e-3
        case .brownDwarf: 0.05
        case .redDwarf: 0.3
        case .whiteDwarf: 0.65
        case .mainSequenceStar: 1.0
        case .neutronStar: 1.8
        case .redGiant: 4.0
        case .blueSupergiant: 20.0
        case .nebula: 500.0
        case .wormhole: 5_000.0
        case .blackHole: 10_000.0
        }
    }

    var realWorldMassLabel: String {
        switch self {
        case .comet: "~10⁻¹⁵ M☉"
        case .rockyPlanet: "1 M⊕"
        case .gasGiant: "1 M_J"
        case .brownDwarf: "0.05 M☉"
        case .redDwarf: "0.3 M☉"
        case .whiteDwarf: "0.65 M☉"
        case .mainSequenceStar: "1.0 M☉"
        case .neutronStar: "1.8 M☉"
        case .redGiant: "4.0 M☉"
        case .blueSupergiant: "20 M☉"
        case .nebula: "500 M☉"
        case .wormhole: "~5×10³ M☉"
        case .blackHole: "10⁴ M☉"
        }
    }

    var localizedSubtitle: String {
        "\(chineseName) · \(realWorldMassLabel)"
    }

    /// Monotonically increasing simulation mass tuned for lively, readable desktop orbits.
    var baseSimulationMass: CGFloat {
        switch self {
        case .comet: 0.6
        case .rockyPlanet: 1.2
        case .gasGiant: 3.2
        case .brownDwarf: 6.5
        case .redDwarf: 12.0
        case .whiteDwarf: 20.0
        case .mainSequenceStar: 32.0
        case .neutronStar: 52.0
        case .redGiant: 78.0
        case .blueSupergiant: 125.0
        case .nebula: 180.0
        case .wormhole: 260.0
        case .blackHole: 400.0
        }
    }

    /// Relative visual core diameter factor (gives compact objects vs giants authentic contrast).
    var visualRadiusScale: CGFloat {
        switch self {
        case .comet: 0.72
        case .rockyPlanet: 0.78
        case .gasGiant: 0.94
        case .brownDwarf: 0.80
        case .redDwarf: 0.76
        case .whiteDwarf: 0.90
        case .mainSequenceStar: 1.02
        case .neutronStar: 0.92
        case .redGiant: 1.26
        case .blueSupergiant: 1.18
        case .nebula: 1.28
        case .wormhole: 1.18
        case .blackHole: 1.22
        }
    }

    /// Luminous accent color (`#RRGGBB`) used for orbital trails and selection glow.
    var accentHex: String {
        switch self {
        case .comet: "#7CE8FF"
        case .rockyPlanet: "#4DA6FF"
        case .gasGiant: "#E8C088"
        case .brownDwarf: "#B84A78"
        case .redDwarf: "#FF6A3D"
        case .whiteDwarf: "#D8EEFF"
        case .mainSequenceStar: "#FFD166"
        case .neutronStar: "#64F0FF"
        case .redGiant: "#FF5733"
        case .blueSupergiant: "#5CB8FF"
        case .nebula: "#D96BFF"
        case .wormhole: "#7D7AFF"
        case .blackHole: "#FFA63B"
        }
    }

    static func isValidStored(_ raw: String?) -> Bool {
        raw == nil || CelestialBodyType(rawValue: raw!) != nil
    }
}

// MARK: - Multi-System Grouping Modes

/// How pinned tasks are partitioned into independent, gravitationally isolated star systems.
enum StarSystemGrouping: String, Codable, CaseIterable, Identifiable {
    case subject
    case priority
    case tag
    case dueDate

    var id: Self { self }

    var title: String {
        switch self {
        case .subject: "Subject"
        case .priority: "Priority"
        case .tag: "Tag"
        case .dueDate: "Due Date"
        }
    }

    var chineseName: String {
        switch self {
        case .subject: "按学科"
        case .priority: "按优先级"
        case .tag: "按标签"
        case .dueDate: "按截止时间"
        }
    }

    var displayName: String {
        "\(title) (\(chineseName))"
    }

    func group(for entry: Entry, now: Date = .now) -> (id: String, title: String) {
        switch self {
        case .subject:
            let trimmed = entry.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return ("subject:general", "General")
            }
            return ("subject:\(trimmed.lowercased())", trimmed)

        case .priority:
            if entry.effectivePriority == .high {
                return ("priority:high", "High Priority")
            }
            return ("priority:normal", "Normal Priority")

        case .tag:
            if let first = entry.activeTags.first {
                return ("tag:\(first.lowercased())", first)
            }
            return ("tag:untagged", "Untagged")

        case .dueDate:
            guard let days = BubbleSizing.daysRemaining(for: entry, now: now) else {
                return ("due:nodate", "No Due Date")
            }
            if days <= 0 {
                return ("due:today", "Overdue & Today")
            } else if days <= 3 {
                return ("due:soon", "Next 3 Days")
            } else if days <= 7 {
                return ("due:week", "This Week")
            } else {
                return ("due:later", "Later")
            }
        }
    }
}

// MARK: - Star Mode Settings

/// Global preferences for Star Mode, nested inside `BubbleSettings`.
struct StarSettings: Codable, Equatable {
    var gravityScale: Double = 1.0
    var orbitSpacingScale: Double = 1.0
    var showOrbitTrails: Bool = true
    var showCelestialClass: Bool = false
    var baseBodyDiameter: Double = 84.0
    var orbitTrailLength: Int = 64
    var multiSystemEnabled: Bool = false
    var systemGrouping: StarSystemGrouping = .subject
    var tidalCircularization: Double = 1.0
    var slingshotModeEnabled: Bool = false
    var collisionExplosionsEnabled: Bool = true

    static let `default` = StarSettings()
    static let gravityScaleRange: ClosedRange<Double> = 0.2...2.5
    static let orbitSpacingScaleRange: ClosedRange<Double> = 0.7...1.4
    static let baseBodyDiameterRange: ClosedRange<Double> = 56.0...132.0
    static let orbitTrailLengthRange: ClosedRange<Int> = 20...140
    static let tidalCircularizationRange: ClosedRange<Double> = 0.0...2.0

    init() {}

    private enum CodingKeys: String, CodingKey {
        case gravityScale
        case orbitSpacingScale
        case showOrbitTrails
        case showCelestialClass
        case baseBodyDiameter
        case orbitTrailLength
        case multiSystemEnabled
        case systemGrouping
        case tidalCircularization
        case slingshotModeEnabled
        case collisionExplosionsEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let d = StarSettings()
        gravityScale = try container.decodeIfPresent(Double.self, forKey: .gravityScale) ?? d.gravityScale
        orbitSpacingScale = try container.decodeIfPresent(Double.self, forKey: .orbitSpacingScale) ?? d.orbitSpacingScale
        showOrbitTrails = try container.decodeIfPresent(Bool.self, forKey: .showOrbitTrails) ?? d.showOrbitTrails
        showCelestialClass = try container.decodeIfPresent(Bool.self, forKey: .showCelestialClass) ?? d.showCelestialClass
        baseBodyDiameter = try container.decodeIfPresent(Double.self, forKey: .baseBodyDiameter) ?? d.baseBodyDiameter
        orbitTrailLength = try container.decodeIfPresent(Int.self, forKey: .orbitTrailLength) ?? d.orbitTrailLength
        multiSystemEnabled = try container.decodeIfPresent(Bool.self, forKey: .multiSystemEnabled) ?? d.multiSystemEnabled
        systemGrouping = try container.decodeIfPresent(StarSystemGrouping.self, forKey: .systemGrouping) ?? d.systemGrouping
        tidalCircularization = try container.decodeIfPresent(Double.self, forKey: .tidalCircularization) ?? d.tidalCircularization
        slingshotModeEnabled = try container.decodeIfPresent(Bool.self, forKey: .slingshotModeEnabled) ?? d.slingshotModeEnabled
        collisionExplosionsEnabled = try container.decodeIfPresent(Bool.self, forKey: .collisionExplosionsEnabled) ?? d.collisionExplosionsEnabled
    }

    var clamped: StarSettings {
        var copy = self
        let g = gravityScale.isFinite ? gravityScale : Self.default.gravityScale
        copy.gravityScale = min(max(g, Self.gravityScaleRange.lowerBound), Self.gravityScaleRange.upperBound)

        let s = orbitSpacingScale.isFinite ? orbitSpacingScale : Self.default.orbitSpacingScale
        copy.orbitSpacingScale = min(max(s, Self.orbitSpacingScaleRange.lowerBound), Self.orbitSpacingScaleRange.upperBound)

        let d = baseBodyDiameter.isFinite ? baseBodyDiameter : Self.default.baseBodyDiameter
        copy.baseBodyDiameter = min(max(d, Self.baseBodyDiameterRange.lowerBound), Self.baseBodyDiameterRange.upperBound)

        copy.orbitTrailLength = min(max(orbitTrailLength, Self.orbitTrailLengthRange.lowerBound), Self.orbitTrailLengthRange.upperBound)

        let t = tidalCircularization.isFinite ? tidalCircularization : Self.default.tidalCircularization
        copy.tidalCircularization = min(max(t, Self.tidalCircularizationRange.lowerBound), Self.tidalCircularizationRange.upperBound)
        return copy
    }
}

// MARK: - Deterministic Importance + Deadline → Celestial Mass Resolver

enum CelestialMassResolver {
    static let minBodyDiameter: CGFloat = 40.0
    static let maxBodyDiameter: CGFloat = 122.0

    /// Normalized urgency + importance score in `0...1`.
    static func cosmicScore(for entry: Entry, now: Date = .now) -> Double {
        var importanceScore = 0.0
        if entry.effectivePriority == .high { importanceScore += 0.34 }
        if entry.kind == .exam { importanceScore += 0.16 }
        if entry.hasTag(TaskTag.project.rawValue) { importanceScore += 0.08 }
        if entry.kind == .study { importanceScore -= 0.04 }
        importanceScore = min(max(importanceScore, 0.0), 0.60)

        let dueScore: Double
        if let days = BubbleSizing.daysRemaining(for: entry, now: now) {
            if days > 30.0 {
                dueScore = 0.10
            } else if days > 14.0 {
                let t = (30.0 - days) / 16.0
                dueScore = 0.10 + (0.24 - 0.10) * t
            } else if days > 7.0 {
                let t = (14.0 - days) / 7.0
                dueScore = 0.24 + (0.40 - 0.24) * t
            } else if days > 3.0 {
                let t = (7.0 - days) / 4.0
                dueScore = 0.40 + (0.56 - 0.40) * t
            } else if days > 1.0 {
                let t = (3.0 - days) / 2.0
                dueScore = 0.56 + (0.72 - 0.56) * t
            } else if days > 0.0 {
                let t = 1.0 - days
                dueScore = 0.72 + (0.84 - 0.72) * t
            } else {
                let overdueDays = min(max(-days, 0.0), 4.0)
                dueScore = min(1.0, 0.86 + overdueDays * 0.035)
            }
        } else {
            dueScore = 0.12
        }

        return min(max(dueScore * 0.68 + importanceScore * 0.64, 0.0), 1.0)
    }

    /// Maps `cosmicScore` monotonically onto all 13 celestial body classes.
    static func autoType(for entry: Entry, now: Date = .now) -> CelestialBodyType {
        let score = cosmicScore(for: entry, now: now)
        switch score {
        case ..<0.10: return .comet
        case ..<0.19: return .rockyPlanet
        case ..<0.28: return .gasGiant
        case ..<0.36: return .brownDwarf
        case ..<0.44: return .redDwarf
        case ..<0.52: return .whiteDwarf
        case ..<0.61: return .mainSequenceStar
        case ..<0.69: return .neutronStar
        case ..<0.77: return .redGiant
        case ..<0.84: return .blueSupergiant
        case ..<0.90: return .nebula
        case ..<0.96: return .wormhole
        default: return .blackHole
        }
    }

    /// Uses explicit per-entry override when valid, otherwise auto-assigns by mass order.
    static func resolvedType(for entry: Entry, now: Date = .now) -> CelestialBodyType {
        if let raw = entry.celestialType, let override = CelestialBodyType(rawValue: raw) {
            return override
        }
        return autoType(for: entry, now: now)
    }

    /// Simulation mass used for Newtonian gravity and orbital dynamics.
    static func resolvedMass(for entry: Entry, now: Date = .now) -> CGFloat {
        let type = resolvedType(for: entry, now: now)
        let score = cosmicScore(for: entry, now: now)
        return type.baseSimulationMass * CGFloat(0.88 + 0.24 * score)
    }

    /// Core visual diameter in desktop points before margin for halos/rings/tails.
    static func resolvedDiameter(for entry: Entry, settings: BubbleSettings, now: Date = .now) -> CGFloat {
        let type = resolvedType(for: entry, now: now)
        let score = cosmicScore(for: entry, now: now)
        let base = CGFloat(settings.star.clamped.baseBodyDiameter)
        let scaled = base * 0.74 * type.visualRadiusScale * CGFloat(0.94 + 0.14 * score)
        return min(max(scaled, minBodyDiameter), maxBodyDiameter)
    }
}
