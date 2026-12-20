import CoreGraphics
import Foundation

// MARK: - Celestial Render Cache Key

struct CelestialRenderSpec: Hashable {
    let pixelSize: Int
    let type: CelestialBodyType
    let seed: UInt32
    let isHighlighted: Bool

    static let pixelBuckets: [Int] = [160, 240, 320, 420]

    init(pixelSize: Int, type: CelestialBodyType, seed: UInt32, isHighlighted: Bool) {
        self.pixelSize = max(48, pixelSize)
        self.type = type
        self.seed = seed
        self.isHighlighted = isHighlighted
    }

    init(coreDiameter: CGFloat, displayScale: CGFloat, type: CelestialBodyType, seed: UInt32, isHighlighted: Bool) {
        let safeScale = displayScale.isFinite ? min(max(displayScale, 1.0), 3.0) : 2.0
        let target = Int((max(coreDiameter, 36.0) * 1.75 * safeScale).rounded(.up))
        var chosen = Self.pixelBuckets.last ?? 420
        for bucket in Self.pixelBuckets where bucket >= target {
            chosen = bucket
            break
        }
        self.init(pixelSize: chosen, type: type, seed: seed, isHighlighted: isHighlighted)
    }

    var cacheKey: NSString {
        "\(pixelSize)|\(type.rawValue)|\(seed)|\(isHighlighted ? 1 : 0)" as NSString
    }
}

// MARK: - Procedural Celestial Body Renderer

/// Synthesizes premultiplied RGBA8 `CGImage` sprites for all 13 celestial body classes
/// in normalized coordinates `u, v ∈ [-1.75, +1.75]` where `coreRadius = 1.0`.
enum CelestialRenderer {
    static let coordExtent: Float = 1.75

    private final class ImageCacheBox: @unchecked Sendable {
        let cache: NSCache<NSString, CGImage> = {
            let c = NSCache<NSString, CGImage>()
            c.countLimit = 96
            return c
        }()
    }

    private static let cacheBox = ImageCacheBox()
    private static let srgbColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func image(for spec: CelestialRenderSpec) -> CGImage? {
        let key = spec.cacheKey
        if let cached = cacheBox.cache.object(forKey: key) {
            return cached
        }
        let buffer = renderBuffer(for: spec)
        let size = spec.pixelSize
        let data = Data(buffer)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
            .union(.byteOrder32Big)
        guard let cgImage = CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: size * 4,
            space: srgbColorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        ) else {
            return nil
        }
        cacheBox.cache.setObject(cgImage, forKey: key)
        return cgImage
    }

    /// Renders a `pixelSize × pixelSize` premultiplied RGBA8 buffer.
    /// Row `0` corresponds to top (`v = +1.75`), row `size - 1` to bottom (`v = -1.75`).
    static func renderBuffer(for spec: CelestialRenderSpec) -> [UInt8] {
        let size = spec.pixelSize
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        let invSize = 1.0 / Float(size)
        let extent = coordExtent
        let seedF = Float(spec.seed & 0x0FFF) * 0.137
        let highlightBoost: Float = spec.isHighlighted ? 1.12 : 1.0

        for py in 0..<size {
            let v = extent - ((Float(py) + 0.5) * invSize) * (2.0 * extent)
            let rowBase = py * size * 4
            for px in 0..<size {
                let u = -extent + ((Float(px) + 0.5) * invSize) * (2.0 * extent)
                let sample = shadePixel(type: spec.type, u: u, v: v, seed: seedF)
                let a = clamp01(sample.a)
                if a <= 0.001 { continue }

                // Gentle edge vignette well inside extent so sprites never clip against panel bounds
                let rBox = max(abs(u), abs(v))
                let edgeFade = smoothstep(extent, extent - 0.18, rBox)
                let outA = clamp01(a * edgeFade)
                if outA <= 0.001 { continue }

                let r = clamp01(sample.r * highlightBoost)
                let g = clamp01(sample.g * highlightBoost)
                let b = clamp01(sample.b * highlightBoost)

                let idx = rowBase + px * 4
                let aByte = UInt8((outA * 255.0).rounded())
                let rByte = min(aByte, UInt8((r * outA * 255.0).rounded()))
                let gByte = min(aByte, UInt8((g * outA * 255.0).rounded()))
                let bByte = min(aByte, UInt8((b * outA * 255.0).rounded()))
                bytes[idx] = rByte
                bytes[idx + 1] = gByte
                bytes[idx + 2] = bByte
                bytes[idx + 3] = aByte
            }
        }
        return bytes
    }

    // MARK: - Pixel Sample Helper

    private struct RGBA {
        var r: Float
        var g: Float
        var b: Float
        var a: Float
    }

    private static func shadePixel(type: CelestialBodyType, u: Float, v: Float, seed: Float) -> RGBA {
        switch type {
        case .comet: return shadeComet(u: u, v: v, seed: seed)
        case .rockyPlanet: return shadeRockyPlanet(u: u, v: v, seed: seed)
        case .gasGiant: return shadeGasGiant(u: u, v: v, seed: seed)
        case .brownDwarf: return shadeBrownDwarf(u: u, v: v, seed: seed)
        case .redDwarf: return shadeRedDwarf(u: u, v: v, seed: seed)
        case .whiteDwarf: return shadeWhiteDwarf(u: u, v: v, seed: seed)
        case .mainSequenceStar: return shadeMainSequenceStar(u: u, v: v, seed: seed)
        case .neutronStar: return shadeNeutronStar(u: u, v: v, seed: seed)
        case .redGiant: return shadeRedGiant(u: u, v: v, seed: seed)
        case .blueSupergiant: return shadeBlueSupergiant(u: u, v: v, seed: seed)
        case .nebula: return shadeNebula(u: u, v: v, seed: seed)
        case .wormhole: return shadeWormhole(u: u, v: v, seed: seed)
        case .blackHole: return shadeBlackHole(u: u, v: v, seed: seed)
        }
    }

    // MARK: - Math & Noise Primitives

    @inline(__always)
    private static func clamp01(_ x: Float) -> Float {
        min(max(x, 0.0), 1.0)
    }

    @inline(__always)
    private static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float {
        a + (b - a) * clamp01(t)
    }

    @inline(__always)
    private static func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
        let span = e1 - e0
        if abs(span) < 1e-6 { return x >= e1 ? 1.0 : 0.0 }
        let t = clamp01((x - e0) / span)
        return t * t * (3.0 - 2.0 * t)
    }

    @inline(__always)
    private static func hash2(_ x: Float, _ y: Float) -> Float {
        let d = sin(x * 127.1 + y * 311.7) * 43_758.5453
        return d - floor(d)
    }

    private static func valueNoise(_ x: Float, _ y: Float) -> Float {
        let ix = floor(x)
        let iy = floor(y)
        let fx = x - ix
        let fy = y - iy
        let sx = fx * fx * (3.0 - 2.0 * fx)
        let sy = fy * fy * (3.0 - 2.0 * fy)

        let a = hash2(ix, iy)
        let b = hash2(ix + 1, iy)
        let c = hash2(ix, iy + 1)
        let d = hash2(ix + 1, iy + 1)
        return mix(mix(a, b, sx), mix(c, d, sx), sy)
    }

    private static func fbm(_ x: Float, _ y: Float, octaves: Int = 4) -> Float {
        var sum: Float = 0
        var amp: Float = 0.5
        var freq: Float = 1.0
        var norm: Float = 0
        for _ in 0..<octaves {
            sum += valueNoise(x * freq, y * freq) * amp
            norm += amp
            freq *= 2.07
            amp *= 0.5
        }
        return norm > 0 ? sum / norm : 0
    }

    private static func blendOver(dst: RGBA, src: RGBA) -> RGBA {
        let invSrcA = 1.0 - src.a
        let outA = src.a + dst.a * invSrcA
        guard outA > 1e-5 else { return RGBA(r: 0, g: 0, b: 0, a: 0) }
        return RGBA(
            r: (src.r * src.a + dst.r * dst.a * invSrcA) / outA,
            g: (src.g * src.a + dst.g * dst.a * invSrcA) / outA,
            b: (src.b * src.a + dst.b * dst.a * invSrcA) / outA,
            a: clamp01(outA)
        )
    }

    // MARK: - 1. Comet (彗星)

    private static func shadeComet(u: Float, v: Float, seed: Float) -> RGBA {
        // Rotate tail axis to sweep toward upper-right
        let cosA: Float = 0.80
        let sinA: Float = 0.60
        let tx = u * cosA + v * sinA
        let ty = -u * sinA + v * cosA

        var out = RGBA(r: 0, g: 0, b: 0, a: 0)

        // Sweeping cyan ion tail (straight, narrow) + warm dust tail (wider, slightly curved)
        if tx > -0.18 {
            let along = max(0, tx + 0.12)
            let ionWidth = 0.08 + along * 0.22
            let ionMask = exp(-pow(ty / ionWidth, 2.0)) * exp(-along * 1.15) * smoothstep(-0.18, 0.16, tx)
            let ionStreak = 0.72 + 0.28 * fbm(tx * 4.5 + seed, ty * 12.0, octaves: 3)
            let ionA = clamp01(ionMask * ionStreak * 0.82)
            out = blendOver(dst: out, src: RGBA(r: 0.40, g: 0.90, b: 1.0, a: ionA))

            let dustCurve = ty + along * along * 0.14
            let dustWidth = 0.14 + along * 0.34
            let dustMask = exp(-pow(dustCurve / dustWidth, 2.0)) * exp(-along * 1.45) * smoothstep(-0.12, 0.20, tx)
            let dustA = clamp01(dustMask * 0.56)
            out = blendOver(dst: out, src: RGBA(r: 0.88, g: 0.92, b: 0.98, a: dustA))
        }

        // Glowing aquamarine coma centered slightly lower-left
        let cx = u + 0.14
        let cy = v + 0.10
        let r = sqrt(cx * cx + cy * cy)
        let coma = exp(-r * r * 3.8)
        out = blendOver(dst: out, src: RGBA(r: 0.54, g: 0.96, b: 1.0, a: clamp01(coma * 0.78)))

        // Craggy icy nucleus
        let crag = (fbm(cx * 5.2 + seed, cy * 5.2 - seed, octaves: 3) - 0.5) * 0.09
        let nucR: Float = 0.40 + crag
        let nucAA = smoothstep(nucR + 0.03, nucR - 0.02, r)
        if nucAA > 0.001 {
            let nx = cx / max(nucR, 0.1)
            let ny = cy / max(nucR, 0.1)
            let nz = sqrt(max(0, 1.0 - nx * nx - ny * ny))
            let ndotl = max(0.0, nx * -0.45 + ny * 0.48 + nz * 0.75)
            let shade = 0.38 + 0.72 * ndotl
            let speck = fbm(cx * 10.0 - seed, cy * 10.0 + seed, octaves: 2)
            let nr = clamp01((0.72 + 0.24 * speck) * shade)
            let ng = clamp01((0.88 + 0.12 * speck) * shade)
            let nb = clamp01((0.96 + 0.04 * speck) * shade)
            out = blendOver(dst: out, src: RGBA(r: nr, g: ng, b: nb, a: nucAA))
        }

        return out
    }

    // MARK: - 2. Rocky Planet (岩石行星 — Earth-like)

    private static func shadeRockyPlanet(u: Float, v: Float, seed: Float) -> RGBA {
        let r = sqrt(u * u + v * v)
        let coreR: Float = 0.94

        // Soft blue atmospheric limb halo outside planet
        let atmoHalo = exp(-pow(max(0, r - coreR + 0.06) / 0.18, 2.0)) * 0.52
        let out = RGBA(r: 0.32, g: 0.68, b: 1.0, a: clamp01(atmoHalo * smoothstep(1.36, 0.90, r)))

        let aa = smoothstep(coreR + 0.025, coreR - 0.02, r)
        if aa <= 0.001 { return out }

        let nx = u / coreR
        let ny = v / coreR
        let nz = sqrt(max(0, 1.0 - min(1.0, nx * nx + ny * ny)))

        // Surface noise warped by sphere curvature
        let sx = nx * 2.2 + seed
        let sy = ny * 2.2 - seed * 0.7
        let terrain = fbm(sx + nz * 0.4, sy + nz * 0.2, octaves: 4)
        let detail = fbm(sx * 2.6 + 3.1, sy * 2.6 - 1.7, octaves: 3)
        let lat = abs(ny)

        var cr: Float
        var cg: Float
        var cb: Float
        if lat > 0.80 + (detail - 0.5) * 0.12 {
            // Polar ice caps
            cr = 0.90; cg = 0.95; cb = 0.99
        } else if terrain > 0.52 {
            // Continents: emerald lowlands -> warm ochre highlands
            let elev = clamp01((terrain - 0.52) / 0.32)
            cr = mix(0.18, 0.68, elev)
            cg = mix(0.56, 0.58, elev)
            cb = mix(0.24, 0.34, elev)
        } else {
            // Deep ocean -> shallow turquoise shelf
            let depth = clamp01(terrain / 0.52)
            cr = mix(0.03, 0.11, depth)
            cg = mix(0.14, 0.44, depth)
            cb = mix(0.42, 0.78, depth)
        }

        // Wispy white clouds
        let cloud = smoothstep(0.54, 0.78, fbm(nx * 3.1 - seed * 0.5 + ny * 0.5, ny * 2.6 + 2.4, octaves: 3))
        cr = mix(cr, 0.97, cloud * 0.72)
        cg = mix(cg, 0.98, cloud * 0.72)
        cb = mix(cb, 1.00, cloud * 0.72)

        // Day/night Lambertian terminator
        let ndotl = max(0.0, nx * -0.58 + ny * 0.42 + nz * 0.70)
        let oceanSpec: Float = terrain <= 0.52
            ? pow(max(0.0, nx * -0.32 + ny * 0.24 + nz * 0.92), 26.0) * 0.35 * (1.0 - cloud)
            : 0.0
        let light = 0.14 + 0.92 * pow(ndotl, 0.88)
        let fresnel = pow(1.0 - nz, 3.0) * (0.28 + 0.72 * ndotl)

        cr = clamp01(cr * light + oceanSpec + 0.34 * fresnel)
        cg = clamp01(cg * light + oceanSpec + 0.68 * fresnel)
        cb = clamp01(cb * light + oceanSpec * 1.1 + 1.00 * fresnel)

        return blendOver(dst: out, src: RGBA(r: cr, g: cg, b: cb, a: aa))
    }

    // MARK: - 3. Gas Giant (气态巨行星 — Ringed Saturn/Jupiter)

    private static func shadeGasGiant(u: Float, v: Float, seed: Float) -> RGBA {
        let planetR: Float = 0.72
        let r = sqrt(u * u + v * v)

        // Tilt ring plane slightly
        let cosT: Float = 0.96
        let sinT: Float = 0.28
        let ru = u * cosT + v * sinT
        let rv = -u * sinT + v * cosT
        let ringEllipse = sqrt(ru * ru + (rv * 3.1) * (rv * 3.1))

        func ringColor(dist: Float) -> RGBA? {
            if dist < 0.92 || dist > 1.62 { return nil }
            let innerFade = smoothstep(0.92, 0.99, dist)
            let outerFade = smoothstep(1.62, 1.54, dist)
            // Cassini division gap
            let cassini = 1.0 - 0.86 * exp(-pow((dist - 1.30) / 0.036, 2.0))
            let fineBand = 0.68 + 0.32 * sin(dist * 58.0 + seed) * cos(dist * 21.0)
            let alpha = clamp01(innerFade * outerFade * cassini * fineBand * 0.80)
            if alpha <= 0.005 { return nil }
            let t = (dist - 0.92) / (1.62 - 0.92)
            let rr = mix(0.94, 0.74, t)
            let rg = mix(0.84, 0.66, t)
            let rb = mix(0.68, 0.56, t)
            return RGBA(r: rr, g: rg, b: rb, a: alpha)
        }

        var out = RGBA(r: 0, g: 0, b: 0, a: 0)
        // Back half of ring (behind planet)
        if rv > 0, let rc = ringColor(dist: ringEllipse) {
            out = blendOver(dst: out, src: RGBA(r: rc.r * 0.84, g: rc.g * 0.82, b: rc.b * 0.80, a: rc.a))
        }

        // Planet sphere
        let aa = smoothstep(planetR + 0.025, planetR - 0.02, r)
        if aa > 0.001 {
            let nx = u / planetR
            let ny = v / planetR
            let nz = sqrt(max(0, 1.0 - min(1.0, nx * nx + ny * ny)))
            let turb = (fbm(nx * 3.0 + seed, ny * 6.0, octaves: 3) - 0.5) * 0.14
            let bandPos = ny * 7.2 + turb
            let b1 = 0.5 + 0.5 * sin(bandPos * 2.1 + seed)
            let b2 = 0.5 + 0.5 * cos(bandPos * 4.7)
            var cr = mix(0.68, 0.96, b1) * (0.88 + 0.12 * b2)
            var cg = mix(0.46, 0.82, b1) * (0.86 + 0.14 * b2)
            var cb = mix(0.30, 0.60, b1) * (0.85 + 0.15 * b2)

            // Subtle warm Jovian storm oval
            let sx = (nx - 0.18) / 0.24
            let sy = (ny + 0.20) / 0.12
            let storm = exp(-(sx * sx + sy * sy) * 1.4)
            cr = mix(cr, 0.88, storm * 0.55)
            cg = mix(cg, 0.42, storm * 0.55)
            cb = mix(cb, 0.28, storm * 0.55)

            let ndotl = max(0.0, nx * -0.52 + ny * 0.44 + nz * 0.73)
            let light = 0.18 + 0.88 * pow(ndotl, 0.86)
            let rim = pow(1.0 - nz, 3.2) * 0.28
            out = blendOver(
                dst: out,
                src: RGBA(
                    r: clamp01(cr * light + rim * 0.95),
                    g: clamp01(cg * light + rim * 0.80),
                    b: clamp01(cb * light + rim * 0.58),
                    a: aa
                )
            )
        }

        // Front half of ring (in front of planet)
        if rv <= 0, let rc = ringColor(dist: ringEllipse) {
            out = blendOver(dst: out, src: rc)
        }

        return out
    }

    // MARK: - 4. Brown Dwarf (褐矮星)

    private static func shadeBrownDwarf(u: Float, v: Float, seed: Float) -> RGBA {
        let r = sqrt(u * u + v * v)
        let coreR: Float = 0.88
        let halo = exp(-pow(max(0, r - coreR + 0.08) / 0.24, 2.0)) * 0.42
        let out = RGBA(r: 0.72, g: 0.22, b: 0.42, a: clamp01(halo * smoothstep(1.48, 0.85, r)))

        let aa = smoothstep(coreR + 0.025, coreR - 0.02, r)
        if aa <= 0.001 { return out }

        let nx = u / coreR
        let ny = v / coreR
        let nz = sqrt(max(0, 1.0 - min(1.0, nx * nx + ny * ny)))
        let swirl = fbm(nx * 2.8 + seed, ny * 5.2 - seed, octaves: 4)
        let band = 0.5 + 0.5 * sin(ny * 10.5 + swirl * 3.8)
        let glowCrack = smoothstep(0.58, 0.92, band * (0.65 + 0.35 * swirl))

        let baseR = mix(0.26, 0.62, band)
        let baseG = mix(0.10, 0.22, band)
        let baseB = mix(0.18, 0.38, band)
        let limb = 0.42 + 0.58 * pow(nz, 0.6)
        let cr = clamp01(baseR * limb + glowCrack * 0.52)
        let cg = clamp01(baseG * limb + glowCrack * 0.18)
        let cb = clamp01(baseB * limb + glowCrack * 0.12)
        return blendOver(dst: out, src: RGBA(r: cr, g: cg, b: cb, a: aa))
    }

    // MARK: - 5. Red Dwarf (红矮星)

    private static func shadeRedDwarf(u: Float, v: Float, seed: Float) -> RGBA {
        let r = sqrt(u * u + v * v)
        let coreR: Float = 0.68
        let corona = exp(-pow(max(0, r - coreR * 0.68) / 0.28, 2.0)) * 0.48
        let out = RGBA(r: 0.88, g: 0.22, b: 0.12, a: clamp01(corona * smoothstep(1.32, 0.62, r)))

        let aa = smoothstep(coreR + 0.03, coreR - 0.02, r)
        if aa <= 0.001 { return out }

        let nx = u / coreR
        let ny = v / coreR
        let nz = sqrt(max(0, 1.0 - min(1.0, nx * nx + ny * ny)))
        let gran = fbm(nx * 4.8 + seed, ny * 4.8 - seed, octaves: 4)
        let flare = smoothstep(0.64, 0.96, gran)
        let temp = clamp01(pow(nz, 0.62) * 0.70 + flare * 0.34)

        let cr = clamp01(mix(0.52, 0.94, temp))
        let cg = clamp01(mix(0.08, 0.40, temp * temp))
        let cb = clamp01(mix(0.05, 0.16, pow(temp, 3.0)))
        return blendOver(dst: out, src: RGBA(r: cr, g: cg, b: cb, a: aa))
    }

    // MARK: - 6. White Dwarf (白矮星)

    private static func shadeWhiteDwarf(u: Float, v: Float, seed: Float) -> RGBA {
        let r = sqrt(u * u + v * v)
        let coreR: Float = 0.68
        let glow = exp(-r * r * 1.9) * 0.86
        let spikeX = exp(-abs(v) * 16.0) * exp(-abs(u) * 1.35) * 0.74
        let spikeY = exp(-abs(u) * 16.0) * exp(-abs(v) * 1.35) * 0.74
        let diag1 = exp(-abs(u - v) * 20.0) * exp(-r * 2.2) * 0.34
        let diag2 = exp(-abs(u + v) * 20.0) * exp(-r * 2.2) * 0.34
        // Delicate ionized planetary-nebula ring so White Dwarf reads distinctly as a high-density star.
        let nebulaRing = exp(-pow((r - 1.06) / 0.085, 2.0)) * (0.48 + 0.16 * sin(atan2(v, u) * 5.0 + seed))
        let haloA = clamp01((glow + spikeX + spikeY + diag1 + diag2 + nebulaRing * 0.65) * smoothstep(1.70, 0.56, r))
        let haloR = clamp01(mix(0.76, 0.42, nebulaRing))
        let haloG = clamp01(mix(0.92, 0.86, nebulaRing))
        let haloB: Float = 1.0
        var out = RGBA(r: haloR, g: haloG, b: haloB, a: haloA)

        let aa = smoothstep(coreR + 0.03, coreR - 0.02, r)
        if aa > 0.001 {
            let nx = u / coreR
            let ny = v / coreR
            let nz = sqrt(max(0, 1.0 - min(1.0, nx * nx + ny * ny)))
            let shimmer = fbm(nx * 6.0 + seed, ny * 6.0, octaves: 2)
            let cr = clamp01(mix(0.72, 1.00, pow(nz, 0.42) * 0.9 + shimmer * 0.1))
            let cg = clamp01(mix(0.90, 1.00, pow(nz, 0.42) * 0.9 + shimmer * 0.1))
            let cb: Float = 1.00
            out = blendOver(dst: out, src: RGBA(r: cr, g: cg, b: cb, a: aa))
        }
        return out
    }

    // MARK: - 7. Main-Sequence Star (恒星 — Sun-like)

    private static func shadeMainSequenceStar(u: Float, v: Float, seed: Float) -> RGBA {
        let r = sqrt(u * u + v * v)
        let coreR: Float = 0.88
        let corona = exp(-pow(max(0, r - coreR * 0.62) / 0.42, 2.0)) * 0.68
        let rayNoise = 0.78 + 0.22 * sin(atan2(v, u) * 9.0 + seed)
        let out = RGBA(r: 1.0, g: 0.76, b: 0.28, a: clamp01(corona * rayNoise * smoothstep(1.64, 0.78, r)))

        let aa = smoothstep(coreR + 0.03, coreR - 0.02, r)
        if aa <= 0.001 { return out }

        let nx = u / coreR
        let ny = v / coreR
        let nz = sqrt(max(0, 1.0 - min(1.0, nx * nx + ny * ny)))
        let gran = fbm(nx * 6.0 + seed, ny * 6.0 + seed * 0.4, octaves: 4)
        let spot = smoothstep(0.24, 0.34, gran)
        let temp = clamp01(pow(nz, 0.48) * 0.82 + (gran - 0.5) * 0.28) * (0.76 + 0.24 * spot)

        let cr = clamp01(mix(0.95, 1.00, temp))
        let cg = clamp01(mix(0.48, 0.96, temp))
        let cb = clamp01(mix(0.10, 0.76, pow(temp, 2.2)))
        return blendOver(dst: out, src: RGBA(r: cr, g: cg, b: cb, a: aa))
    }

    // MARK: - 8. Neutron Star / Pulsar (中子星)

    private static func shadeNeutronStar(u: Float, v: Float, seed: Float) -> RGBA {
        let r = sqrt(u * u + v * v)
        let coreR: Float = 0.48

        // Diagonal relativistic polar pulsar jets
        let cosA: Float = 0.76
        let sinA: Float = 0.65
        let ju = u * cosA + v * sinA
        let jv = -u * sinA + v * cosA
        let jetWidth = 0.045 + abs(jv) * 0.14
        let jetMask = exp(-pow(ju / jetWidth, 2.0)) * exp(-abs(jv) * 0.88) * smoothstep(1.70, 0.20, abs(jv))

        // Dipole magnetosphere arcs
        let arcR = sqrt((ju * 1.15) * (ju * 1.15) + (jv * 0.78) * (jv * 0.78))
        let arc1 = exp(-pow((arcR - 0.72) / 0.045, 2.0)) * (1.0 - smoothstep(0.0, 0.95, abs(jv)))
        let arc2 = exp(-pow((arcR - 1.04) / 0.038, 2.0)) * (1.0 - smoothstep(0.0, 1.25, abs(jv))) * 0.65

        let halo = exp(-r * r * 2.4) * 0.72
        let bgA = clamp01(halo + jetMask * 0.90 + (arc1 + arc2) * 0.56)
        var out = RGBA(
            r: clamp01(mix(0.28, 0.76, jetMask)),
            g: clamp01(mix(0.76, 0.98, jetMask)),
            b: 1.0,
            a: bgA
        )

        let aa = smoothstep(coreR + 0.03, coreR - 0.02, r)
        if aa > 0.001 {
            let nx = u / coreR
            let ny = v / coreR
            let nz = sqrt(max(0, 1.0 - min(1.0, nx * nx + ny * ny)))
            let pulse = 0.9 + 0.1 * sin(seed + ny * 8.0)
            let cr = clamp01(mix(0.45, 0.98, pow(nz, 0.45)) * pulse)
            let cg = clamp01(mix(0.88, 1.00, pow(nz, 0.45)) * pulse)
            out = blendOver(dst: out, src: RGBA(r: cr, g: cg, b: 1.0, a: aa))
        }
        return out
    }

    // MARK: - 9. Red Giant (红巨星)

    private static func shadeRedGiant(u: Float, v: Float, seed: Float) -> RGBA {
        let r = sqrt(u * u + v * v)
        let coreR: Float = 1.02
        let corona = exp(-pow(max(0, r - coreR * 0.72) / 0.38, 2.0)) * 0.74
        let edgePlume = fbm(u * 2.6 + seed, v * 2.6 - seed, octaves: 3)
        let out = RGBA(
            r: 1.0,
            g: mix(0.22, 0.48, edgePlume),
            b: 0.10,
            a: clamp01(corona * (0.72 + 0.38 * edgePlume) * smoothstep(1.68, 0.88, r))
        )

        let aa = smoothstep(coreR + 0.035, coreR - 0.025, r)
        if aa <= 0.001 { return out }

        let nx = u / coreR
        let ny = v / coreR
        let nz = sqrt(max(0, 1.0 - min(1.0, nx * nx + ny * ny)))
        // Large boiling convective super-granules
        let cells = fbm(nx * 2.9 + seed, ny * 2.9 - seed * 0.6, octaves: 4)
        let hot = smoothstep(0.32, 0.85, cells)
        let limb = pow(nz, 0.62)
        let temp = clamp01(limb * 0.68 + hot * 0.46)

        let cr = clamp01(mix(0.56, 1.00, temp))
        let cg = clamp01(mix(0.10, 0.62, temp * temp))
        let cb = clamp01(mix(0.04, 0.22, pow(temp, 3.0)))
        return blendOver(dst: out, src: RGBA(r: cr, g: cg, b: cb, a: aa))
    }

    // MARK: - 10. Blue Supergiant (蓝超巨星)

    private static func shadeBlueSupergiant(u: Float, v: Float, seed: Float) -> RGBA {
        let r = sqrt(u * u + v * v)
        let coreR: Float = 0.94
        let corona = exp(-pow(max(0, r - coreR * 0.68) / 0.44, 2.0)) * 0.78
        let spikeH = exp(-abs(v) * 14.0) * exp(-abs(u) * 1.4) * 0.46
        let spikeV = exp(-abs(u) * 14.0) * exp(-abs(v) * 1.4) * 0.46
        let out = RGBA(
            r: 0.36,
            g: 0.76,
            b: 1.0,
            a: clamp01((corona + spikeH + spikeV) * smoothstep(1.70, 0.82, r))
        )

        let aa = smoothstep(coreR + 0.03, coreR - 0.02, r)
        if aa <= 0.001 { return out }

        let nx = u / coreR
        let ny = v / coreR
        let nz = sqrt(max(0, 1.0 - min(1.0, nx * nx + ny * ny)))
        let turb = fbm(nx * 4.4 + seed, ny * 4.4 + seed * 0.5, octaves: 4)
        let temp = clamp01(pow(nz, 0.42) * 0.80 + (turb - 0.4) * 0.26)

        let cr = clamp01(mix(0.18, 0.92, pow(temp, 1.6)))
        let cg = clamp01(mix(0.56, 0.98, temp))
        let cb: Float = 1.00
        return blendOver(dst: out, src: RGBA(r: cr, g: cg, b: cb, a: aa))
    }

    // MARK: - 11. Nebula (星云)

    private static func shadeNebula(u: Float, v: Float, seed: Float) -> RGBA {
        let r = sqrt(u * u + v * v)
        let warpX = fbm(u * 1.6 + seed, v * 1.6 - seed, octaves: 3)
        let warpY = fbm(u * 1.6 - seed + 4.1, v * 1.6 + 2.3, octaves: 3)
        let n1 = fbm(u * 2.2 + warpX * 1.4, v * 2.2 + warpY * 1.4, octaves: 4)
        let n2 = fbm(u * 3.1 - warpY * 1.2 + seed, v * 3.1 + warpX * 1.1, octaves: 4)

        let envelope = smoothstep(1.56, 0.25, r)
        let magentaGas = smoothstep(0.28, 0.78, n1) * envelope
        let cyanCore = smoothstep(0.32, 0.76, n2) * exp(-r * r * 1.4)
        let goldKnot = smoothstep(0.62, 0.90, n1 * n2 * 1.8) * envelope

        var cr = magentaGas * 0.92 + cyanCore * 0.24 + goldKnot * 0.90
        var cg = magentaGas * 0.26 + cyanCore * 0.88 + goldKnot * 0.68
        var cb = magentaGas * 0.84 + cyanCore * 1.00 + goldKnot * 0.24
        var alpha = clamp01(max(magentaGas * 0.82, cyanCore * 0.88) + goldKnot * 0.35)

        // Embedded bright protostars
        let gx = floor((u + 2.0) * 14.0)
        let gy = floor((v + 2.0) * 14.0)
        let starChance = hash2(gx + seed, gy - seed)
        if starChance > 0.90 && r < 1.18 {
            let lx = (u + 2.0) * 14.0 - gx - 0.5
            let ly = (v + 2.0) * 14.0 - gy - 0.5
            let sd = sqrt(lx * lx + ly * ly)
            let spark = exp(-sd * sd * 28.0) * smoothstep(1.18, 0.2, r)
            cr += spark * 1.2
            cg += spark * 1.2
            cb += spark * 1.3
            alpha = clamp01(alpha + spark * 0.9)
        }

        return RGBA(r: clamp01(cr), g: clamp01(cg), b: clamp01(cb), a: alpha)
    }

    // MARK: - 12. Wormhole (虫洞 — Einstein-Rosen Bridge)

    private static func shadeWormhole(u: Float, v: Float, seed: Float) -> RGBA {
        let r = sqrt(u * u + v * v)
        let throatR: Float = 0.60
        let angle = atan2(v, u)

        // Spiral Einstein-Rosen lensing rings outside throat
        let spiral = sin(angle * 3.0 + log(max(r, 0.12)) * 9.0 + seed) * 0.5 + 0.5
        let lensRing1 = exp(-pow((r - throatR - 0.05) / 0.08, 2.0))
        let lensRing2 = exp(-pow((r - 0.94) / 0.14, 2.0)) * (0.45 + 0.55 * spiral)
        let outerDistort = exp(-pow((r - 1.18) / 0.26, 2.0)) * (0.35 + 0.65 * spiral) * 0.52

        let cr = lensRing1 * 0.68 + lensRing2 * 0.42 + outerDistort * 0.56
        let cg = lensRing1 * 0.96 + lensRing2 * 0.66 + outerDistort * 0.34
        let cb = lensRing1 * 1.00 + lensRing2 * 1.00 + outerDistort * 0.98
        var out = RGBA(r: clamp01(cr), g: clamp01(cg), b: clamp01(cb), a: clamp01(lensRing1 * 0.95 + lensRing2 * 0.72 + outerDistort))

        // Deep curved sapphire-indigo throat with warped interior stars
        let throatAA = smoothstep(throatR + 0.025, throatR - 0.02, r)
        if throatAA > 0.001 {
            let t = r / throatR
            let warpSwirl = fbm(u * 4.2 / max(0.28, t) + seed, v * 4.2 / max(0.28, t), octaves: 3)
            var tr = mix(0.02, 0.14, t * t) + warpSwirl * 0.14
            var tg = mix(0.04, 0.28, t * t) + warpSwirl * 0.24
            var tb = mix(0.16, 0.58, t) + warpSwirl * 0.30

            // Tiny stretched interior stars from distant universe
            let starAngle = floor((angle + Float.pi) * 9.0)
            let starRing = floor(t * 7.0)
            if hash2(starAngle + seed, starRing) > 0.80 {
                let dR = abs(t * 7.0 - starRing - 0.5)
                let dA = abs((angle + Float.pi) * 9.0 - starAngle - 0.5)
                let glint = exp(-(dR * dR * 22.0 + dA * dA * 18.0))
                tr += glint * 0.85
                tg += glint * 0.95
                tb += glint * 1.0
            }

            // Bright cyan inner event rim
            let innerRim = pow(t, 5.0)
            tr += innerRim * 0.45
            tg += innerRim * 0.88
            tb += innerRim * 1.00

            out = blendOver(dst: out, src: RGBA(r: clamp01(tr), g: clamp01(tg), b: clamp01(tb), a: throatAA))
        }

        return out
    }

    // MARK: - 13. Black Hole (黑洞 — Gargantua-style Relativistic Accretion)

    private static func shadeBlackHole(u: Float, v: Float, seed: Float) -> RGBA {
        let shadowR: Float = 0.54
        let r = sqrt(u * u + v * v)

        // Slight relativistic tilt for horizontal accretion disk
        let cosA: Float = 0.985
        let sinA: Float = 0.173
        let du = u * cosA + v * sinA
        let dv = -u * sinA + v * cosA

        // 1. Wide flat accretion disk (Doppler-brightened on left approaching side)
        let diskR = sqrt(du * du + (dv * 4.4) * (dv * 4.4))
        let diskMask = smoothstep(0.56, 0.72, diskR) * smoothstep(1.66, 1.02, diskR) * exp(-pow(dv / 0.19, 2.0))
        let diskNoise = 0.65 + 0.35 * fbm(diskR * 7.0 + seed, atan2(dv * 4.4, du) * 2.5, octaves: 3)
        let doppler = mix(0.68, 1.38, clamp01(0.5 - du * 0.38))

        // 2. Gravitationally lensed upper & lower plasma arches curving over/under shadow
        let archR = sqrt((du * 0.92) * (du * 0.92) + (dv * 1.18) * (dv * 1.18))
        let archMask = exp(-pow((archR - 0.68) / 0.11, 2.0)) * smoothstep(0.18, 0.58, abs(dv))
        let archNoise = 0.72 + 0.28 * fbm(du * 4.0 - seed, dv * 4.0, octaves: 3)

        // 3. Razor-bright golden-white photon ring right around event horizon
        let photonRing = exp(-pow((r - 0.565) / 0.036, 2.0)) * 1.25

        let backDiskIntensity = diskMask * diskNoise * doppler * (dv >= 0 ? 0.92 : 0.0)
        let archIntensity = archMask * archNoise * 0.78

        func plasmaColor(_ i: Float) -> (Float, Float, Float) {
            let x = clamp01(i)
            return (
                clamp01(mix(0.88, 1.00, x)),
                clamp01(mix(0.32, 0.88, x * x)),
                clamp01(mix(0.06, 0.62, pow(x, 3.0)))
            )
        }

        // Back disk + lensed arches
        let bgI = clamp01(backDiskIntensity + archIntensity)
        let bgC = plasmaColor(bgI)
        var out = RGBA(r: bgC.0, g: bgC.1, b: bgC.2, a: clamp01(bgI * 0.96))

        // Event horizon pure black shadow
        let shadowAA = smoothstep(shadowR + 0.03, shadowR - 0.015, r)
        if shadowAA > 0.001 {
            out = blendOver(dst: out, src: RGBA(r: 0.01, g: 0.01, b: 0.02, a: shadowAA))
        }

        // Photon ring
        if photonRing > 0.01 {
            let pA = clamp01(photonRing)
            let pC = plasmaColor(0.86)
            out = blendOver(dst: out, src: RGBA(r: pC.0, g: pC.1, b: pC.2, a: pA))
        }

        // Front half of accretion disk crossing in front of event horizon shadow
        if dv < 0.05 {
            let frontI = clamp01(diskMask * diskNoise * doppler * smoothstep(0.05, -0.06, dv))
            if frontI > 0.01 {
                let fc = plasmaColor(frontI)
                out = blendOver(dst: out, src: RGBA(r: fc.0, g: fc.1, b: fc.2, a: clamp01(frontI * 0.98)))
            }
        }

        return out
    }
}

// MARK: - Procedural VFX Sprite Renderer (FBM Nebula, Shock Shell, Optical Flare, Plasma Beam, Dust Fan)

enum CelestialVFXRenderer {
    enum VFXKind: String, CaseIterable, Hashable {
        case nebulaBlast
        case shockShell
        case opticalFlare
        case plasmaBeam
        case dustFan
    }

    private final class ImageCacheBox: @unchecked Sendable {
        let cache: NSCache<NSString, CGImage> = {
            let c = NSCache<NSString, CGImage>()
            c.countLimit = 128
            return c
        }()
    }

    private final class InFlightBox: @unchecked Sendable {
        private let lock = NSLock()
        private var keys: Set<String> = []

        func begin(_ key: String) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return keys.insert(key).inserted
        }

        func end(_ key: String) {
            lock.lock()
            keys.remove(key)
            lock.unlock()
        }
    }

    private static let cacheBox = ImageCacheBox()
    private static let inFlightBox = InFlightBox()
    private static let srgbColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// Non-blocking cache lookup. On miss, dispatches async background synthesis on `.utility` QoS
    /// and returns `nil` immediately so the main thread never stalls on procedural FBM generation.
    static func cachedImage(kind: VFXKind, accentHex: String) -> CGImage? {
        let normalized = normalizeHex(accentHex)
        let keyString = "\(kind.rawValue)|\(normalized)"
        let key = keyString as NSString
        if let cached = cacheBox.cache.object(forKey: key) {
            return cached
        }
        if inFlightBox.begin(keyString) {
            DispatchQueue.global(qos: .utility).async {
                defer { inFlightBox.end(keyString) }
                _ = Self.image(kind: kind, accentHex: normalized)
            }
        }
        return nil
    }

    /// Asynchronously prewarms all VFX sprite kinds for the given accent colors on a background queue.
    static func prewarm(accentHexes: [String]) {
        var unique: [String] = []
        var seen: Set<String> = []
        for raw in ["#FFFFFF", "#7CE8FF", "#FFE2AA", "#A8E6FF", "#FFE6B8"] + accentHexes {
            let normalized = normalizeHex(raw)
            if seen.insert(normalized).inserted {
                unique.append(normalized)
            }
        }
        var workItems: [(VFXKind, String, String)] = []
        for hex in unique {
            for kind in VFXKind.allCases {
                let keyString = "\(kind.rawValue)|\(hex)"
                if cacheBox.cache.object(forKey: keyString as NSString) == nil && inFlightBox.begin(keyString) {
                    workItems.append((kind, hex, keyString))
                }
            }
        }
        guard !workItems.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async {
            for (kind, hex, keyString) in workItems {
                _ = Self.image(kind: kind, accentHex: hex)
                inFlightBox.end(keyString)
            }
        }
    }

    static func image(kind: VFXKind, accentHex: String) -> CGImage? {
        let normalized = normalizeHex(accentHex)
        let key = "\(kind.rawValue)|\(normalized)" as NSString
        if let cached = cacheBox.cache.object(forKey: key) {
            return cached
        }
        let rendered = renderBuffer(kind: kind, accentHex: normalized)
        let data = Data(rendered.bytes)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
            .union(.byteOrder32Big)
        guard let cgImage = CGImage(
            width: rendered.width,
            height: rendered.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: rendered.width * 4,
            space: srgbColorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        ) else {
            return nil
        }
        cacheBox.cache.setObject(cgImage, forKey: key)
        return cgImage
    }

    static func renderBuffer(kind: VFXKind, accentHex: String) -> (width: Int, height: Int, bytes: [UInt8]) {
        let normalized = normalizeHex(accentHex)
        let accent = hexRGB(normalized)
        let width: Int
        let height: Int
        switch kind {
        case .nebulaBlast: width = 96; height = 96
        case .shockShell: width = 112; height = 112
        case .opticalFlare: width = 96; height = 96
        case .plasmaBeam: width = 128; height = 40
        case .dustFan: width = 112; height = 56
        }

        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let invW = 1.0 / Float(width)
        let invH = 1.0 / Float(height)
        let seed = Float(normalized.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) } & 0x03FF) * 0.173

        for py in 0..<height {
            let vNorm = (Float(py) + 0.5) * invH // 0 top .. 1 bottom
            let vSigned = (0.5 - vNorm) * 2.0     // +1 top .. -1 bottom
            let rowBase = py * width * 4
            for px in 0..<width {
                let uNorm = (Float(px) + 0.5) * invW // 0 left .. 1 right
                let uSigned = (uNorm - 0.5) * 2.0    // -1 left .. +1 right

                let r: Float
                let g: Float
                let b: Float
                let a: Float

                switch kind {
                case .nebulaBlast:
                    let rad = sqrt(uSigned * uSigned + vSigned * vSigned)
                    let edge = smoothstep(0.98, 0.56, rad)
                    if edge <= 0.001 { continue }
                    let wx = fbm(uSigned * 2.4 + seed, vSigned * 2.4 - seed, octaves: 3) - 0.5
                    let wy = fbm(uSigned * 2.4 - seed + 3.1, vSigned * 2.4 + seed - 1.7, octaves: 3) - 0.5
                    let n1 = fbm((uSigned + wx * 0.95) * 3.1 + seed, (vSigned + wy * 0.95) * 3.1, octaves: 3)
                    let n2 = fbm((uSigned - wy * 0.70) * 5.6 - seed, (vSigned + wx * 0.70) * 5.6, octaves: 2)
                    let lacy = pow(clamp01(n1 * 0.78 + n2 * 0.32), 1.35)
                    let gaussian = exp(-rad * rad * 3.1)
                    let core = exp(-rad * rad * 10.5)
                    let density = clamp01((lacy * gaussian * 1.45 + core * 0.55) * edge)
                    if density <= 0.002 { continue }
                    // Warm golden-white inner furnace transitioning into lacy accent tendrils
                    let heatMix = clamp01(core * 1.2 + (1.0 - rad) * lacy * 0.45)
                    r = mix(accent.0, 1.0, heatMix)
                    g = mix(accent.1, 0.90, heatMix)
                    b = mix(accent.2, 0.68, heatMix * 0.85)
                    a = clamp01(density * 0.92)

                case .shockShell:
                    let rad = sqrt(uSigned * uSigned + vSigned * vSigned)
                    let outerFade = smoothstep(0.98, 0.82, rad)
                    if outerFade <= 0.001 || rad < 0.25 { continue }
                    let ang = atan2(vSigned, uSigned)
                    let ca = cos(ang)
                    let sa = sin(ang)
                    let clump = fbm(ca * 3.2 + seed, sa * 3.2 - seed, octaves: 3)
                    let fine = fbm(ca * 8.5 - seed + rad * 4.0, sa * 8.5 + seed - rad * 4.0, octaves: 2)
                    let rFront: Float = 0.78 + (clump - 0.5) * 0.06
                    let distFromFront = rad - rFront
                    // Sharp luminous outer front + trailing turbulent wake inward
                    let frontBand = exp(-pow(distFromFront / 0.042, 2.0))
                    let wake = distFromFront < 0 ? exp(-pow(distFromFront / 0.16, 2.0)) * (0.40 + 0.60 * fine) : 0
                    let angularMod = 0.58 + 0.68 * clump
                    let intensity = clamp01((frontBand * 1.15 + wake * 0.58) * angularMod * outerFade)
                    if intensity <= 0.002 { continue }
                    let hot = clamp01(frontBand * 0.82 + fine * 0.18)
                    r = mix(accent.0, 1.0, hot)
                    g = mix(accent.1, 0.96, hot)
                    b = mix(accent.2, 0.88, hot * 0.9)
                    a = clamp01(intensity)

                case .opticalFlare:
                    let rad = sqrt(uSigned * uSigned + vSigned * vSigned)
                    let edge = smoothstep(0.98, 0.70, rad)
                    if edge <= 0.001 { continue }
                    let core = exp(-rad * rad * 46.0)
                    let innerCorona = exp(-rad * rad * 11.0)
                    let halo = exp(-rad * rad * 3.6)
                    // Delicate JWST/Hubble cross diffraction spikes
                    let spikeX = exp(-pow(abs(vSigned) / 0.022, 2.0)) * exp(-abs(uSigned) * 3.4)
                    let spikeY = exp(-pow(abs(uSigned) / 0.022, 2.0)) * exp(-abs(vSigned) * 3.4)
                    // Faint 45-degree secondary spikes
                    let d1 = (uSigned + vSigned) * 0.70710678
                    let d2 = (uSigned - vSigned) * 0.70710678
                    let diag1 = exp(-pow(abs(d1) / 0.018, 2.0)) * exp(-abs(d2) * 5.2) * 0.42
                    let diag2 = exp(-pow(abs(d2) / 0.018, 2.0)) * exp(-abs(d1) * 5.2) * 0.42
                    let spikeSum = clamp01(spikeX + spikeY + diag1 + diag2)
                    let total = clamp01((core * 1.35 + innerCorona * 0.65 + halo * 0.34 + spikeSum * 0.78) * edge)
                    if total <= 0.002 { continue }
                    let whiteMix = clamp01(core * 1.4 + spikeSum * 0.55 + innerCorona * 0.45)
                    r = mix(accent.0, 1.0, whiteMix)
                    g = mix(accent.1, 0.96, whiteMix)
                    b = mix(accent.2, 0.90, whiteMix)
                    a = total

                case .plasmaBeam:
                    // Base at left (uNorm = 0) tapering & glowing outward to tip (uNorm = 1)
                    let baseIn = smoothstep(0.0, 0.07, uNorm)
                    let tipOut = smoothstep(1.0, 0.68, uNorm)
                    let longFade = exp(-uNorm * 2.15) * baseIn * tipOut
                    if longFade <= 0.002 { continue }
                    let striation = 0.68 + 0.52 * fbm(uNorm * 9.5 + seed, vSigned * 3.2 - seed, octaves: 2)
                    let sheathW: Float = 0.14 + uNorm * 0.40
                    let spineW: Float = 0.055 + uNorm * 0.085
                    let sheath = exp(-pow(vSigned / sheathW, 2.0))
                    let spine = exp(-pow(vSigned / spineW, 2.0))
                    let beamA = clamp01((sheath * 0.62 + spine * 0.85) * longFade * striation)
                    if beamA <= 0.002 { continue }
                    let coreMix = clamp01(spine * 1.15 * (1.0 - uNorm * 0.45))
                    r = mix(accent.0, 1.0, coreMix)
                    g = mix(accent.1, 0.99, coreMix)
                    b = mix(accent.2, 0.96, coreMix)
                    a = beamA

                case .dustFan:
                    // Gently curved FBM dust tail fan emanating from left center
                    let baseIn = smoothstep(0.0, 0.10, uNorm)
                    let tipOut = smoothstep(1.0, 0.60, uNorm)
                    let longFade = exp(-uNorm * 1.85) * baseIn * tipOut
                    if longFade <= 0.002 { continue }
                    let curveCenter = -uNorm * uNorm * 0.24
                    let fanW: Float = 0.18 + uNorm * 0.50
                    let dy = (vSigned - curveCenter) / fanW
                    let mask = exp(-dy * dy * 1.8)
                    let dustTex = 0.58 + 0.56 * fbm(uNorm * 5.2 + seed, vSigned * 4.5 + seed, octaves: 2)
                    let outA = clamp01(mask * longFade * dustTex * 0.72)
                    if outA <= 0.002 { continue }
                    r = mix(accent.0, 1.0, 0.55)
                    g = mix(accent.1, 0.92, 0.55)
                    b = mix(accent.2, 0.76, 0.45)
                    a = outA
                }

                let idx = rowBase + px * 4
                let aByte = UInt8((clamp01(a) * 255.0).rounded())
                let rByte = min(aByte, UInt8((clamp01(r) * clamp01(a) * 255.0).rounded()))
                let gByte = min(aByte, UInt8((clamp01(g) * clamp01(a) * 255.0).rounded()))
                let bByte = min(aByte, UInt8((clamp01(b) * clamp01(a) * 255.0).rounded()))
                bytes[idx] = rByte
                bytes[idx + 1] = gByte
                bytes[idx + 2] = bByte
                bytes[idx + 3] = aByte
            }
        }
        return (width, height, bytes)
    }

    // MARK: - Self-Contained Math & Hex Helpers

    @inline(__always)
    private static func clamp01(_ x: Float) -> Float {
        min(max(x, 0.0), 1.0)
    }

    @inline(__always)
    private static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float {
        a + (b - a) * clamp01(t)
    }

    @inline(__always)
    private static func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
        let span = e1 - e0
        if abs(span) < 1e-6 { return x >= e1 ? 1.0 : 0.0 }
        let t = clamp01((x - e0) / span)
        return t * t * (3.0 - 2.0 * t)
    }

    @inline(__always)
    private static func hash2(_ x: Float, _ y: Float) -> Float {
        let d = sin(x * 127.1 + y * 311.7) * 43_758.5453
        return d - floor(d)
    }

    private static func valueNoise(_ x: Float, _ y: Float) -> Float {
        let ix = floor(x)
        let iy = floor(y)
        let fx = x - ix
        let fy = y - iy
        let sx = fx * fx * (3.0 - 2.0 * fx)
        let sy = fy * fy * (3.0 - 2.0 * fy)
        let a = hash2(ix, iy)
        let b = hash2(ix + 1, iy)
        let c = hash2(ix, iy + 1)
        let d = hash2(ix + 1, iy + 1)
        return mix(mix(a, b, sx), mix(c, d, sx), sy)
    }

    private static func fbm(_ x: Float, _ y: Float, octaves: Int = 4) -> Float {
        var sum: Float = 0
        var amp: Float = 0.5
        var freq: Float = 1.0
        var norm: Float = 0
        for _ in 0..<octaves {
            sum += valueNoise(x * freq, y * freq) * amp
            norm += amp
            freq *= 2.07
            amp *= 0.5
        }
        return norm > 0 ? sum / norm : 0
    }

    private static func normalizeHex(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .uppercased()
        if trimmed.count == 6, UInt32(trimmed, radix: 16) != nil {
            return "#\(trimmed)"
        }
        return "#FFD166"
    }

    private static func hexRGB(_ hex: String) -> (Float, Float, Float) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else {
            return (1.0, 0.82, 0.40)
        }
        let r = Float((val >> 16) & 0xFF) / 255.0
        let g = Float((val >> 8) & 0xFF) / 255.0
        let b = Float(val & 0xFF) / 255.0
        return (r, g, b)
    }
}
