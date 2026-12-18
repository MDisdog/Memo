import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Physical Optical Specification

/// Cache key and quantized optical parameters for a procedurally rendered 3D liquid-glass sphere.
struct BubbleOpticsSpec: Hashable {
    let pixelSize: Int
    let colorHex: String
    let opacityStep: Int
    let isHighlighted: Bool
    let reduceTransparency: Bool

    static let pixelBuckets: [Int] = [160, 224, 288, 360, 448]

    init(
        pixelSize: Int,
        colorHex: String,
        opacityStep: Int,
        isHighlighted: Bool,
        reduceTransparency: Bool
    ) {
        self.pixelSize = max(32, pixelSize)
        self.colorHex = BubbleColor.normalize(colorHex) ?? BubbleColor.defaultHex
        self.opacityStep = min(max(opacityStep, 0), 50)
        self.isHighlighted = isHighlighted
        self.reduceTransparency = reduceTransparency
    }

    init(
        diameter: CGFloat,
        displayScale: CGFloat,
        colorHex: String,
        opacity: Double,
        isHighlighted: Bool,
        reduceTransparency: Bool
    ) {
        let bucket = Self.bucketedPixelSize(diameter: diameter, scale: displayScale)
        let lo = BubbleSettings.opacityRange.lowerBound
        let hi = BubbleSettings.opacityRange.upperBound
        let safeOpacity = opacity.isFinite ? opacity : BubbleSettings.default.opacity
        let clamped = min(max(safeOpacity, lo), hi)
        let norm = (clamped - lo) / max(hi - lo, 0.001)
        let step = Int((norm * 50.0).rounded())
        self.init(
            pixelSize: bucket,
            colorHex: colorHex,
            opacityStep: step,
            isHighlighted: isHighlighted,
            reduceTransparency: reduceTransparency
        )
    }

    static func bucketedPixelSize(diameter: CGFloat, scale: CGFloat) -> Int {
        let safeScale = scale.isFinite ? min(max(scale, 1.0), 3.0) : 2.0
        let target = Int((max(diameter, 32.0) * safeScale).rounded(.up))
        for bucket in pixelBuckets where bucket >= target {
            return bucket
        }
        return pixelBuckets.last ?? 448
    }

    var cacheKey: NSString {
        "\(pixelSize)|\(colorHex)|\(opacityStep)|\(isHighlighted ? 1 : 0)|\(reduceTransparency ? 1 : 0)" as NSString
    }
}

// MARK: - Procedural 3D Optical Soap-Bubble / Liquid-Glass Renderer

/// Synthesizes premultiplied-alpha sRGB `CGImage` textures of a 3D spherical soap film /
/// Liquid Glass orb using Beer-Lambert limb absorption, total-internal-reflection edge definition,
/// thin-film spectral interference, lower-right refracted caustics, and conformal curved window
/// specular reflections. Results are cached in an `NSCache` for zero-cost 120 Hz display.
enum BubbleOpticsRenderer {
    private final class ImageCacheBox: @unchecked Sendable {
        let cache: NSCache<NSString, CGImage> = {
            let c = NSCache<NSString, CGImage>()
            c.countLimit = 96
            return c
        }()
    }

    private static let cacheBox = ImageCacheBox()
    private static let srgbColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func image(for spec: BubbleOpticsSpec) -> CGImage? {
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

    /// Renders a `pixelSize × pixelSize` RGBA8 premultiplied pixel buffer.
    /// Coordinate convention: row `py = 0` is TOP (`v = +1`), `py = size - 1` is BOTTOM (`v = -1`).
    static func renderBuffer(for spec: BubbleOpticsSpec) -> [UInt8] {
        let size = spec.pixelSize
        var buffer = [UInt8](repeating: 0, count: size * size * 4)

        let normOp = Float(spec.opacityStep) / 50.0
        let isClear = BubbleColor.isClear(spec.colorHex)
        let rgb = BubbleColor.rgbComponents(spec.colorHex) ?? (1.0, 1.0, 1.0)
        let tintR = Float(rgb.red)
        let tintG = Float(rgb.green)
        let tintB = Float(rgb.blue)
        let boost: Float = spec.isHighlighted ? 1.16 : 1.0

        // Jewel-rich deep limb tint + luminous transmitted caustic tint for colored glass
        let (deepR, deepG, deepB) = enhanceChroma(r: tintR, g: tintG, b: tintB, darken: 0.72)
        let (brightR, brightG, brightB) = (
            min(1.0, tintR * 0.58 + 0.42),
            min(1.0, tintG * 0.58 + 0.42),
            min(1.0, tintB * 0.58 + 0.42)
        )

        // 3D studio key-light pole positioned so the curved reflection hugs r ≈ 0.75–0.84
        // (framing centered typography cleanly without ever intersecting text)
        let keyPole = normalize3(-0.56, 0.80, -0.12)
        let keyTangentFrame = makeTangentFrame(around: keyPole)
        let pin1 = normalize3(-0.52, 0.83, -0.16)
        let pin2 = normalize3(0.60, -0.78, -0.15)
        let keyDir2D = normalize2(-0.56, 0.80)
        let causticDir2D = normalize2(0.616, -0.788) // ~4:45 lower-right

        let invHalf = 2.0 / Float(size)
        let aaInner: Float = 1.0 - 1.6 / Float(size)

        for py in 0..<size {
            // py = 0 is TOP (v = +1), py = size - 1 is BOTTOM (v = -1)
            let v = 1.0 - (Float(py) + 0.5) * invHalf
            let rowBase = py * size * 4

            for px in 0..<size {
                let u = (Float(px) + 0.5) * invHalf - 1.0
                let rSq = u * u + v * v
                if rSq >= 1.0 { continue }

                let r = sqrt(rSq)
                let aa = smoothstep(1.0, aaInner, r)
                if aa <= 0.0001 { continue }

                let nz = sqrt(max(0.0, 1.0 - rSq))
                let nx = u
                let ny = v

                var accR: Float = 0
                var accG: Float = 0
                var accB: Float = 0
                var accA: Float = 0

                if spec.reduceTransparency {
                    renderReduceTransparencyPixel(
                        u: u, v: v, r: r, nx: nx, ny: ny, nz: nz,
                        isClear: isClear,
                        tintR: tintR, tintG: tintG, tintB: tintB,
                        deepR: deepR, deepG: deepG, deepB: deepB,
                        brightR: brightR, brightG: brightG, brightB: brightB,
                        boost: boost,
                        keyPole: keyPole,
                        keyFrame: keyTangentFrame,
                        causticDir2D: causticDir2D,
                        accR: &accR, accG: &accG, accB: &accB, accA: &accA
                    )
                } else {
                    renderCrystalGlassPixel(
                        u: u, v: v, r: r, nx: nx, ny: ny, nz: nz,
                        normOp: normOp,
                        isClear: isClear,
                        tintR: tintR, tintG: tintG, tintB: tintB,
                        deepR: deepR, deepG: deepG, deepB: deepB,
                        brightR: brightR, brightG: brightG, brightB: brightB,
                        boost: boost,
                        keyPole: keyPole,
                        keyFrame: keyTangentFrame,
                        pin1: pin1,
                        pin2: pin2,
                        keyDir2D: keyDir2D,
                        causticDir2D: causticDir2D,
                        accR: &accR, accG: &accG, accB: &accB, accA: &accA
                    )
                }

                // Final anti-aliased edge coverage, strictly maintaining premultiplied R,G,B <= A
                let outA = min(max(accA * aa, 0.0), 1.0)
                let outR = min(max(accR * aa, 0.0), outA)
                let outG = min(max(accG * aa, 0.0), outA)
                let outB = min(max(accB * aa, 0.0), outA)

                let idx = rowBase + px * 4
                buffer[idx] = UInt8((outR * 255.0 + 0.5).rounded(.down))
                buffer[idx + 1] = UInt8((outG * 255.0 + 0.5).rounded(.down))
                buffer[idx + 2] = UInt8((outB * 255.0 + 0.5).rounded(.down))
                buffer[idx + 3] = UInt8((outA * 255.0 + 0.5).rounded(.down))
            }
        }

        return buffer
    }

    // MARK: - Crystal Liquid-Glass / Soap-Bubble Pixel Shader

    @inline(__always)
    private static func renderCrystalGlassPixel(
        u: Float, v: Float, r: Float, nx: Float, ny: Float, nz: Float,
        normOp: Float,
        isClear: Bool,
        tintR: Float, tintG: Float, tintB: Float,
        deepR: Float, deepG: Float, deepB: Float,
        brightR: Float, brightG: Float, brightB: Float,
        boost: Float,
        keyPole: Vec3,
        keyFrame: (arc: Vec3, rad: Vec3),
        pin1: Vec3,
        pin2: Vec3,
        keyDir2D: Vec2,
        causticDir2D: Vec2,
        accR: inout Float, accG: inout Float, accB: inout Float, accA: inout Float
    ) {
        let shell = pow(1.0 - nz, 1.85)
        let invR: Float = r > 1e-4 ? (1.0 / r) : 0.0
        let dirX = u * invR
        let dirY = v * invR

        // 1. Beer-Lambert spherical shell volume & subtle studio dome reflection
        if isClear {
            let baseA = 0.010 + normOp * 0.26 + shell * (0.14 + normOp * 0.34)
            let topMix = smoothstep(-0.35, 0.85, v)
            let lowerBounce = smoothstep(-0.15, -0.92, v) * shell
            let bodyR = mix(0.72, 0.95, topMix) + lowerBounce * 0.05
            let bodyG = mix(0.83, 0.97, topMix) + lowerBounce * 0.03
            let bodyB = mix(0.96, 1.00, topMix)
            sourceOver(
                srcR: min(1.0, bodyR), srcG: min(1.0, bodyG), srcB: min(1.0, bodyB),
                srcA: min(0.88, baseA),
                accR: &accR, accG: &accG, accB: &accB, accA: &accA
            )
        } else {
            let bodyA = 0.020 + normOp * 0.16 + shell * (0.22 + normOp * 0.42)
            let limbMix = smoothstep(0.15, 0.92, shell)
            let bodyR = mix(tintR, deepR, limbMix * 0.70)
            let bodyG = mix(tintG, deepG, limbMix * 0.70)
            let bodyB = mix(tintB, deepB, limbMix * 0.70)
            sourceOver(
                srcR: bodyR, srcG: bodyG, srcB: bodyB,
                srcA: min(0.92, bodyA),
                accR: &accR, accG: &accG, accB: &accB, accA: &accA
            )
        }

        // 2. Sub-surface total-internal-reflection (TIR) dark refractive meniscus near limb
        //    Keeps crystal glass crisply outlined on bright white wallpapers without muddying dark ones.
        let tirDist = (r - 0.955) / 0.048
        let tirBand = exp(-tirDist * tirDist) * smoothstep(1.0, 0.985, r)
        let lightAlignment = max(0.0, nx * keyDir2D.x + ny * keyDir2D.y)
        let tirMod = 1.0 - 0.34 * lightAlignment
        let occDist = (r - 0.87) / 0.085
        let innerOcc = exp(-occDist * occDist) * (0.55 + 0.45 * max(0.0, -lightAlignment + 0.25))

        if isClear {
            let tirA = (tirBand * 0.175 * tirMod + innerOcc * 0.042) * (1.0 - 0.15 * normOp)
            sourceOver(srcR: 0.05, srcG: 0.09, srcB: 0.18, srcA: tirA, accR: &accR, accG: &accG, accB: &accB, accA: &accA)
        } else {
            let tirA = (tirBand * 0.155 * tirMod + innerOcc * 0.045)
            sourceOver(
                srcR: deepR * 0.24, srcG: deepG * 0.24, srcB: deepB * 0.26,
                srcA: tirA,
                accR: &accR, accG: &accG, accB: &accB, accA: &accA
            )
        }

        // 3. Thin-film soap-bubble spectral interference in the curved outer shell
        let iridMask = pow(1.0 - nz, 2.15) * smoothstep(0.42, 0.89, r)
        if iridMask > 0.002 {
            // Snell refraction in soap film (n ≈ 1.33)
            let sinSqT = (1.0 - nz * nz) / (1.33 * 1.33)
            let cosThetaT = sqrt(max(0.0, 1.0 - sinSqT))
            // Smooth organic film-thickness gradient + subtle swirl
            let filmD = 0.62 - 0.20 * v + 0.14 * u + 0.09 * sin(2.5 * u - 1.8 * v) + 0.05 * cos(3.2 * v + 1.1 * u)
            let opd = 4.0 * Float.pi * 1.33 * filmD * cosThetaT
            let specR = 0.5 + 0.5 * cos(opd / 0.65 + Float.pi)
            let specG = 0.5 + 0.5 * cos(opd / 0.53 + Float.pi)
            let specB = 0.5 + 0.5 * cos(opd / 0.45 + Float.pi)

            // Blend with pearl-white so colors feel refined and glassy
            let irR = specR * 0.66 + 0.34
            let irG = specG * 0.66 + 0.34
            let irB = specB * 0.66 + 0.34
            let iridBase: Float = isClear ? 0.28 : 0.15
            let iridA = iridMask * iridBase * (0.85 + 0.25 * (1.0 - normOp)) * boost
            sourceOver(srcR: irR, srcG: irG, srcB: irB, srcA: min(0.55, iridA), accR: &accR, accG: &accG, accB: &accB, accA: &accA)
        }

        // 4. Internal refracted caustic crescent (lower-right ~4:45, opposite key light)
        let causticDot = max(0.0, dirX * causticDir2D.x + dirY * causticDir2D.y)
        if causticDot > 0.01 {
            let angularLobe = pow(causticDot, 2.35)
            let broadBand = exp(-pow((r - 0.855) / 0.105, 2.0))
            let rimFlare = exp(-pow((r - 0.950) / 0.032, 2.0)) * pow(causticDot, 3.0)

            let cR: Float = isClear ? 1.00 : brightR
            let cG: Float = isClear ? 0.985 : brightG
            let cB: Float = isClear ? 0.95 : brightB

            let broadA = angularLobe * broadBand * (isClear ? 0.34 : 0.42) * boost
            sourceOver(srcR: cR, srcG: cG, srcB: cB, srcA: min(0.75, broadA), accR: &accR, accG: &accG, accB: &accB, accA: &accA)

            let flareA = rimFlare * 0.68 * boost
            sourceOver(srcR: 1.0, srcG: 0.99, srcB: 0.97, srcA: min(0.92, flareA), accR: &accR, accG: &accG, accB: &accB, accA: &accA)
        }

        // 5. Conformal 3D curved studio softbox window reflection (upper-left ~10:30 outer dome)
        //    Reflection vector R = 2*nz*N - V
        let rx = 2.0 * nz * nx
        let ry = 2.0 * nz * ny
        let rz = 2.0 * nz * nz - 1.0
        let refl = Vec3(x: rx, y: ry, z: rz)

        let dotKey = dot3(refl, keyPole)
        if dotKey > 0.40 {
            let arcCoord = dot3(refl, keyFrame.arc)
            let radCoord = dot3(refl, keyFrame.rad)
            // Sleek conformal arc hugging the upper-left dome curvature
            let arcHalf: Float = 0.36
            let radHalf: Float = 0.038
            let dArc = max(abs(arcCoord) - arcHalf, 0.0)
            let dRad = max(abs(radCoord) - radHalf, 0.0)
            let boxDist = sqrt(dArc * dArc + dRad * dRad)

            let softHalo = exp(-pow(boxDist / 0.115, 2.0)) * 0.22 * boost
            let crispWindow = smoothstep(0.042, 0.006, boxDist) * 0.68 * boost
            let winA = min(0.92, softHalo + crispWindow)
            if winA > 0.001 {
                sourceOver(srcR: 1.0, srcG: 1.0, srcB: 1.0, srcA: winA, accR: &accR, accG: &accG, accB: &accB, accA: &accA)
            }
        }

        // Crisp specular pinprick glints along dome curvature
        let dPin1 = max(0.0, dot3(refl, pin1))
        if dPin1 > 0.88 {
            let glint1 = pow(dPin1, 130.0) * 0.86 * boost
            sourceOver(srcR: 1.0, srcG: 1.0, srcB: 1.0, srcA: min(0.95, glint1), accR: &accR, accG: &accG, accB: &accB, accA: &accA)
        }
        let dPin2 = max(0.0, dot3(refl, pin2))
        if dPin2 > 0.88 {
            let glint2 = pow(dPin2, 160.0) * 0.54 * boost
            sourceOver(srcR: 1.0, srcG: 0.99, srcB: 0.97, srcA: min(0.84, glint2), accR: &accR, accG: &accG, accB: &accB, accA: &accA)
        }

        // 6. Asymmetric grazing Fresnel specular rim
        let fresnelMask = pow(1.0 - nz, 4.6) * smoothstep(0.72, 0.985, r)
        if fresnelMask > 0.002 {
            let keyRim = pow(max(0.0, nx * keyDir2D.x + ny * keyDir2D.y), 1.6)
            let causticRim = pow(max(0.0, nx * causticDir2D.x + ny * causticDir2D.y), 1.6)
            let rimMod = min(1.0, 0.18 + 0.72 * max(keyRim, causticRim))
            let fresnelA = fresnelMask * rimMod * 0.88 * boost
            sourceOver(srcR: 1.0, srcG: 1.0, srcB: 1.0, srcA: min(0.96, fresnelA), accR: &accR, accG: &accG, accB: &accB, accA: &accA)
        }
    }

    // MARK: - Reduce-Transparency High-Contrast Sculptural Sphere

    @inline(__always)
    private static func renderReduceTransparencyPixel(
        u: Float, v: Float, r: Float, nx: Float, ny: Float, nz: Float,
        isClear: Bool,
        tintR: Float, tintG: Float, tintB: Float,
        deepR: Float, deepG: Float, deepB: Float,
        brightR: Float, brightG: Float, brightB: Float,
        boost: Float,
        keyPole: Vec3,
        keyFrame: (arc: Vec3, rad: Vec3),
        causticDir2D: Vec2,
        accR: inout Float, accG: inout Float, accB: inout Float, accA: inout Float
    ) {
        let invR: Float = r > 1e-4 ? (1.0 / r) : 0.0
        let dirX = u * invR
        let dirY = v * invR
        let shell = pow(1.0 - nz, 1.6)
        let skyGrad = smoothstep(-0.85, 0.85, v)

        let baseR: Float
        let baseG: Float
        let baseB: Float
        if isClear {
            baseR = mix(0.15, 0.28, skyGrad) * (1.0 - 0.18 * shell)
            baseG = mix(0.18, 0.32, skyGrad) * (1.0 - 0.16 * shell)
            baseB = mix(0.24, 0.39, skyGrad) * (1.0 - 0.12 * shell)
        } else {
            let coreR = mix(deepR * 0.68, tintR * 0.92, skyGrad)
            let coreG = mix(deepG * 0.68, tintG * 0.92, skyGrad)
            let coreB = mix(deepB * 0.68, tintB * 0.92, skyGrad)
            baseR = mix(coreR, deepR * 0.55, shell * 0.5)
            baseG = mix(coreG, deepG * 0.55, shell * 0.5)
            baseB = mix(coreB, deepB * 0.55, shell * 0.5)
        }
        sourceOver(srcR: baseR, srcG: baseG, srcB: baseB, srcA: 0.94, accR: &accR, accG: &accG, accB: &accB, accA: &accA)

        // Soft caustic bounce
        let causticDot = max(0.0, dirX * causticDir2D.x + dirY * causticDir2D.y)
        if causticDot > 0.02 {
            let cA = pow(causticDot, 2.5) * exp(-pow((r - 0.86) / 0.10, 2.0)) * 0.36 * boost
            let cR: Float = isClear ? 0.85 : brightR
            let cG: Float = isClear ? 0.92 : brightG
            let cB: Float = isClear ? 1.00 : brightB
            sourceOver(srcR: cR, srcG: cG, srcB: cB, srcA: cA, accR: &accR, accG: &accG, accB: &accB, accA: &accA)
        }

        // Curved dome specular reflection
        let refl = Vec3(x: 2.0 * nz * nx, y: 2.0 * nz * ny, z: 2.0 * nz * nz - 1.0)
        if dot3(refl, keyPole) > 0.40 {
            let arcCoord = dot3(refl, keyFrame.arc)
            let radCoord = dot3(refl, keyFrame.rad)
            let dArc = max(abs(arcCoord) - 0.34, 0.0)
            let dRad = max(abs(radCoord) - 0.036, 0.0)
            let boxDist = sqrt(dArc * dArc + dRad * dRad)
            let winA = (exp(-pow(boxDist / 0.11, 2.0)) * 0.16 + smoothstep(0.040, 0.006, boxDist) * 0.38) * boost
            sourceOver(srcR: 1.0, srcG: 1.0, srcB: 1.0, srcA: winA, accR: &accR, accG: &accG, accB: &accB, accA: &accA)
        }

        // Crisp bevel rim
        let rim = pow(1.0 - nz, 4.4) * smoothstep(0.75, 0.99, r) * 0.55 * boost
        sourceOver(srcR: 1.0, srcG: 1.0, srcB: 1.0, srcA: rim, accR: &accR, accG: &accG, accB: &accB, accA: &accA)
    }

    // MARK: - Math & Color Helpers

    private struct Vec2 {
        let x: Float
        let y: Float
    }

    private struct Vec3 {
        let x: Float
        let y: Float
        let z: Float
    }

    @inline(__always)
    private static func normalize2(_ x: Float, _ y: Float) -> Vec2 {
        let len = max(sqrt(x * x + y * y), 1e-5)
        return Vec2(x: x / len, y: y / len)
    }

    @inline(__always)
    private static func normalize3(_ x: Float, _ y: Float, _ z: Float) -> Vec3 {
        let len = max(sqrt(x * x + y * y + z * z), 1e-5)
        return Vec3(x: x / len, y: y / len, z: z / len)
    }

    @inline(__always)
    private static func dot3(_ a: Vec3, _ b: Vec3) -> Float {
        a.x * b.x + a.y * b.y + a.z * b.z
    }

    @inline(__always)
    private static func cross3(_ a: Vec3, _ b: Vec3) -> Vec3 {
        Vec3(
            x: a.y * b.z - a.z * b.y,
            y: a.z * b.x - a.x * b.z,
            z: a.x * b.y - a.y * b.x
        )
    }

    private static func makeTangentFrame(around pole: Vec3) -> (arc: Vec3, rad: Vec3) {
        // Tangent along the spherical rim arc (perpendicular to pole & view axis +Z)
        let rawArc = cross3(Vec3(x: 0, y: 0, z: 1), pole)
        let arcLen = max(sqrt(dot3(rawArc, rawArc)), 1e-5)
        let arc = Vec3(x: rawArc.x / arcLen, y: rawArc.y / arcLen, z: rawArc.z / arcLen)
        let rawRad = cross3(pole, arc)
        let radLen = max(sqrt(dot3(rawRad, rawRad)), 1e-5)
        let rad = Vec3(x: rawRad.x / radLen, y: rawRad.y / radLen, z: rawRad.z / radLen)
        return (arc, rad)
    }

    @inline(__always)
    private static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float {
        a + (b - a) * min(max(t, 0.0), 1.0)
    }

    @inline(__always)
    private static func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        let span = edge1 - edge0
        if abs(span) < 1e-6 { return x >= edge1 ? 1.0 : 0.0 }
        let t = min(max((x - edge0) / span, 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    /// Boosts chroma toward deep jewel-glass edges while keeping neutrals clean.
    private static func enhanceChroma(r: Float, g: Float, b: Float, darken: Float) -> (Float, Float, Float) {
        let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let satBoost: Float = 1.28
        let sr = min(max(luma + (r - luma) * satBoost, 0.0), 1.0) * darken
        let sg = min(max(luma + (g - luma) * satBoost, 0.0), 1.0) * darken
        let sb = min(max(luma + (b - luma) * satBoost, 0.0), 1.0) * darken
        return (sr, sg, sb)
    }

    /// Premultiplied Porter-Duff `sourceOver` compositing onto `(accR, accG, accB, accA)`.
    @inline(__always)
    private static func sourceOver(
        srcR: Float, srcG: Float, srcB: Float, srcA: Float,
        accR: inout Float, accG: inout Float, accB: inout Float, accA: inout Float
    ) {
        let clampedA = min(max(srcA, 0.0), 1.0)
        if clampedA <= 1e-5 { return }
        let invA = 1.0 - clampedA
        accR = srcR * clampedA + accR * invA
        accG = srcG * clampedA + accG * invA
        accB = srcB * clampedA + accB * invA
        accA = clampedA + accA * invA
    }
}
