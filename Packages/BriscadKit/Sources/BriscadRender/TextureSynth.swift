import BriscadCore
import Foundation
import Metal
import simd

/// Procedural textures for the material library: small RGBA tiles computed on the CPU
/// once per material and kept in a cache. Patterns are seamless (periodic in the tile).
enum TextureSynth {
    static let size = 256

    /// Deterministic hash noise in [0, 1).
    private static func hash(_ x: Int, _ y: Int, _ seed: Int) -> Float {
        var h = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263 &+ seed &* 2246822519)
        h = (h ^ (h >> 13)) &* 1274126177
        h ^= h >> 16
        return Float(h & 0xFFFFFF) / Float(0x1000000)
    }

    /// Value noise periodic with period `period` cells over [0, 1).
    private static func noise(_ u: Float, _ v: Float, period: Int, seed: Int) -> Float {
        let x = u * Float(period), y = v * Float(period)
        let x0 = Int(floor(x)), y0 = Int(floor(y))
        let fx = x - Float(x0), fy = y - Float(y0)
        let sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
        func h(_ i: Int, _ j: Int) -> Float { hash(((i % period) + period) % period, ((j % period) + period) % period, seed) }
        let a = h(x0, y0), b = h(x0 + 1, y0), c = h(x0, y0 + 1), d = h(x0 + 1, y0 + 1)
        return (a + (b - a) * sx) + ((c + (d - c) * sx) - (a + (b - a) * sx)) * sy
    }

    private static func fbm(_ u: Float, _ v: Float, octaves: Int, period: Int, seed: Int) -> Float {
        var sum: Float = 0, amp: Float = 0.5, p = period, total: Float = 0
        for o in 0..<octaves {
            sum += noise(u, v, period: p, seed: seed + o * 17) * amp
            total += amp
            amp *= 0.5
            p *= 2
        }
        return sum / total
    }

    /// Colour of one texel for a material, u/v in [0, 1).
    static func texel(_ m: Material, _ u: Float, _ v: Float) -> SIMD3<Float> {
        let base = SIMD3(m.color.x, m.color.y, m.color.z)
        func frac(_ x: Float) -> Float { x - floor(x) }
        switch m.pattern {
        case .plain:
            return base
        case .plaster:
            let n = fbm(u, v, octaves: 4, period: 8, seed: 1)
            let factor: Float = 0.95 + 0.1 * n
            return base * factor
        case .woodPlanks:
            // Eight planks across the tile, long grain along u, each plank its own tone.
            let planks: Float = 8
            let plank = floor(v * planks)
            let pv = frac(v * planks)
            let tone = 0.85 + 0.3 * hash(Int(plank), 0, 5)
            let grain = fbm(u * 1 + hash(Int(plank), 1, 6), v * 6, octaves: 3, period: 16, seed: Int(plank))
            let streak: Float = 0.9 + 0.2 * sin((u * 40 + grain * 6) * Float.pi)
            let edge: Float = (pv < 0.02 || pv > 0.98) ? 0.6 : 1
            let jointPos: Float = frac(u * 2 + 0.5 * Float(Int(plank) % 2))
            let joint: Float = abs(jointPos - 0.5) < 0.004 ? 0.6 : 1
            let factor: Float = tone * streak * edge * joint
            return base * factor
        case .oak:
            // Straight, slightly wavy grain along u with fine pores.
            let wave = fbm(u * 0.5, v * 2, octaves: 3, period: 4, seed: 9)
            let rings: Float = 0.95 + 0.07 * sin((v * 26 + wave * 1.2) * Float.pi)
            let pores: Float = hash(Int(u * 512), Int(v * 64), 13) > 0.93 ? 0.93 : 1.0
            let factor: Float = rings * pores
            return base * factor
        case .tiles:
            // Four by four tiles with grout.
            let g: Float = 0.012
            let fu = frac(u * 4), fv = frac(v * 4)
            if fu < g || fv < g { return SIMD3(0.55, 0.55, 0.54) }
            let n = fbm(u, v, octaves: 3, period: 8, seed: 3)
            let factor: Float = 0.96 + 0.08 * n
            return base * factor
        case .concrete:
            let n = fbm(u, v, octaves: 5, period: 6, seed: 4)
            let speck: Float = hash(Int(u * 256), Int(v * 256), 11) > 0.97 ? 0.8 : 1.0
            let tone: Float = 0.88 + 0.2 * n
            return base * (tone * speck)
        case .brick:
            // Running bond: four courses per tile, two bricks per course.
            let courses: Float = 4
            let course = floor(v * courses)
            let fv = frac(v * courses)
            let offset: Float = Int(course) % 2 == 0 ? 0 : 0.5
            let fu = frac(u * 2 + offset)
            if fv < 0.08 || fu < 0.04 { return SIMD3(0.78, 0.76, 0.72) }
            let tone: Float = 0.8 + 0.35 * hash(Int(floor(u * 2 + offset)), Int(course), 7)
            let n = fbm(u, v, octaves: 3, period: 12, seed: 8)
            let factor: Float = tone * (0.92 + 0.12 * n)
            return base * factor
        case .cladding:
            // Ten vertical boards with a shadow gap, slight tone differences.
            let boards: Float = 10
            let board = floor(u * boards)
            let fu = frac(u * boards)
            if fu < 0.06 { return base * 0.45 }
            let tone: Float = 0.9 + 0.2 * hash(Int(board), 0, 21)
            let grain = fbm(u * 3, v, octaves: 3, period: 8, seed: 22)
            let factor: Float = tone * (0.93 + 0.12 * grain)
            return base * factor
        case .shadowBoards:
            // Ten boards across the tile (85 mm cover at 850 mm), a deep shadow joint of
            // about 8 mm, sawn surface: long grain along v and fine saw marks across it.
            let boards: Float = 10
            let board = floor(u * boards)
            let fu = frac(u * boards)
            if fu < 0.094 { return base * 0.22 }
            let tone: Float = 0.9 + 0.18 * hash(Int(board), 3, 23)
            let grain: Float = 0.9 + 0.16 * fbm(u * 2 + hash(Int(board), 4, 24), v * 0.5, octaves: 3, period: 16, seed: 25 + Int(board))
            let saw: Float = 0.95 + 0.08 * fbm(u * 0.25, v * 40, octaves: 2, period: 64, seed: 26)
            let knot: Float = hash(Int(board), Int(floor(v * 3)), 27) > 0.9 && abs(frac(v * 3) - 0.5) < 0.04 && abs(fu - 0.55) < 0.12 ? 0.75 : 1
            let edge: Float = fu < 0.12 ? 0.8 : 1    // the rebate catches less light
            let factor: Float = tone * grain * saw * knot * edge
            return base * factor
        case .slats:
            // Nine slats across the tile with 15 mm felt gaps (of 66.7 mm pitch), grain along v.
            let n: Float = 9
            let slat = floor(u * n)
            let fu = frac(u * n)
            if fu > 1 - 0.225 { return SIMD3(0.045, 0.045, 0.05) }
            let tone: Float = 0.9 + 0.16 * hash(Int(slat), 7, 41)
            let grain: Float = 0.9 + 0.16 * fbm(u * 3 + hash(Int(slat), 8, 42), v * 0.6, octaves: 3, period: 16, seed: 43 + Int(slat))
            let edge: Float = fu < 0.03 || fu > 1 - 0.255 ? 0.85 : 1
            let factor: Float = tone * grain * edge
            return base * factor
        case .decking:
            let boards: Float = 10
            let board = floor(v * boards)
            let fv = frac(v * boards)
            if fv < 0.05 { return base * 0.35 }
            let tone: Float = 0.88 + 0.24 * hash(Int(board), 0, 31)
            let grain: Float = 0.92 + 0.14 * fbm(u, v * 4, octaves: 3, period: 12, seed: 32)
            let factor: Float = tone * grain
            return base * factor
        case .roofTiles:
            // Four rows per tile, each tile shaded from its top edge; columns offset per row.
            let rows: Float = 4
            let row = floor(v * rows)
            let fv = frac(v * rows)
            let offset: Float = Int(row) % 2 == 0 ? 0 : 0.5
            let fu = frac(u * 4 + offset)
            let edge: Float = fv < 0.08 ? 0.55 : 1
            let bump: Float = 0.85 + 0.25 * sin(fu * Float.pi)
            let n = fbm(u, v, octaves: 3, period: 8, seed: 41)
            let factor: Float = edge * bump * (0.95 + 0.1 * n)
            return base * factor
        case .stone:
            let n = fbm(u, v, octaves: 5, period: 4, seed: 51)
            let vein: Float = pow(abs(sin((u * 3 + n * 4) * Float.pi)), 24)
            let veinColor = base * 0.55
            let c = base * (0.95 + 0.08 * n)
            let mix: Float = vein * 0.6
            return c * (1 - mix) + veinColor * mix
        case .steel:
            let streak: Float = 0.94 + 0.08 * fbm(u * 1, v * 30, octaves: 2, period: 64, seed: 61)
            return base * streak
        case .blackGlass:
            let n = fbm(u, v, octaves: 2, period: 4, seed: 71)
            return base + SIMD3(repeating: 0.03 * n)
        case .image:
            return base      // loaded from the document's assets by the renderer
        }
    }

    static func makeTexture(_ m: Material, device: MTLDevice) -> MTLTexture? {
        let n = size
        var pixels = [UInt8](repeating: 255, count: n * n * 4)
        for y in 0..<n {
            for x in 0..<n {
                let c = texel(m, (Float(x) + 0.5) / Float(n), (Float(y) + 0.5) / Float(n))
                let i = (y * n + x) * 4
                pixels[i] = UInt8(max(0, min(255, c.x * 255)))
                pixels[i + 1] = UInt8(max(0, min(255, c.y * 255)))
                pixels[i + 2] = UInt8(max(0, min(255, c.z * 255)))
            }
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: n, height: n, mipmapped: true)
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        pixels.withUnsafeBytes { buf in
            tex.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: buf.baseAddress!, bytesPerRow: n * 4)
        }
        return tex
    }
}
