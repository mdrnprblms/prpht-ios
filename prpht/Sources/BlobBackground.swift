//
//  BlobBackground.swift
//  prpht
//
//  Ambient blob field: a Metal-free port of the canvas noise wash. Mirrors the
//  web app's #blob-canvas — domain-warped value noise painted into a tiny
//  internal grid, upscaled, blurred and grained, with the whole colour ramp
//  easing toward the team colour of the card currently in view.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct BlobBackgroundView: View {
    let teamColor: Color
    /// Stops the field entirely while something full-screen is over it. There
    /// is no point painting an ambient background nobody can see, and this is
    /// the most expensive thing the app draws.
    var paused: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Internal grid, upscaled by the draw. Same dimensions as the web canvas:
    /// the smoothing on that upscale is what makes the blob edges soft, so the
    /// grid has to stay small rather than matching screen resolution.
    private let W = 64, H = 132

    @Environment(\.colorScheme) private var scheme
    private var traitDark: Bool { scheme == .dark }

    /// Tracked rather than read inline so toggling Low Power Mode takes effect
    /// on the running app instead of waiting for the next unrelated redraw.
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    /// Redraw cadence. Every frame costs a full CPU noise pass over the grid,
    /// and the field drifts at 0.175 units/second through a noise space whose
    /// features are about a unit across — a frame advances the wash by roughly
    /// 1% of a feature, so there is nothing here that needs a display-rate
    /// redraw. Low Power Mode drops it further: this is ambience, not content.
    private var redrawInterval: Double { lowPower ? 1.0 / 6.0 : 1.0 / 15.0 }

    /// Reference type on purpose: the eased tint is advanced from inside the
    /// Canvas draw, which cannot write to view state, and it must survive the
    /// redraw TimelineView triggers every frame.
    @State private var ease = ColorEase()

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: redrawInterval, paused: paused || reduceMotion)) { timeline in
                Canvas { ctx, size in
                    let ts = timeline.date.timeIntervalSinceReferenceDate
                    let target = washTint(teamColor)
                    let tint = reduceMotion ? target : ease.step(toward: target, ts: ts)
                    guard let cg = field(at: ts, tint: tint, dark: traitDark) else { return }
                    ctx.draw(Image(decorative: cg, scale: 1).interpolation(.high),
                             in: CGRect(origin: .zero, size: size))
                }
            }
            // Post-upscale softening. The web blurs 6px over a 64-wide canvas
            // filling the viewport — i.e. about one cell — so derive it from
            // the cell width instead of hard-coding a point value.
            .blur(radius: max(4, geo.size.width / CGFloat(W)))
            // Overscaled so the blur's soft edge is clipped by the parent's
            // bounds rather than fading out against the page.
            .scaleEffect(1.15)
            .clipped()
            .overlay(GrainOverlay(opacity: traitDark ? 0.068 : 0.144))
        }
        .allowsHitTesting(false)
        .onReceive(NotificationCenter.default.publisher(
            for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    // MARK: field

    private func field(at ts: TimeInterval, tint: SIMD3<Double>, dark: Bool) -> CGImage? {
        // Field drift. Raised from 0.07: the wash was technically moving but
        // too slowly to read as motion over the few seconds a card is on screen.
        let t = ts * 0.175

        /// Ambient wash: the muted companions shared by the coolors palettes
        /// (granite green, lavender blue, pacific cyan, wisteria blue), with
        /// chroma pushed up from the raw swatches — the muted originals painted
        /// the blob EDGES and read as a grey halo around every cloud.
        let wash: [SIMD3<Double>] = [
            SIMD3(63, 146, 114),
            SIMD3(122, 134, 204),
            SIMD3(61, 147, 166),
            SIMD3(138, 164, 224)
        ]
        // Ambient drift: slide both wash stops around the companion ring over a
        // minute or so, out of phase, so the field never sits still.
        func ringStop(_ phase: Double) -> SIMD3<Double> {
            let ph = (sin(ts * 0.075 + phase * 2.1) + 1) / 2 * Double(wash.count - 1)
            let i0 = Int(ph), i1 = min(i0 + 1, wash.count - 1), k = ph - Double(i0)
            return wash[i0] * (1 - k) + wash[i1] * k
        }
        // Colour ramp: trough -> mid cloud -> bright end, all three built from
        // the card's colour so the field reads as that team. The ambient ring
        // is only stirred in: mixed half-and-half it cancelled warm tints
        // against its cool stops and every red card washed out grey.
        let white = SIMD3<Double>(repeating: 255)
        let trough = tint * 0.62
        let crest = tint + (white - tint) * 0.25
        let stop0 = trough + (ringStop(0) - trough) * 0.30
        let stop1 = tint + (ringStop(1) - tint) * 0.18
        let stop2 = crest

        // The theme background is painted BY the field, not left to the page,
        // so the blur has real colour to feather into at the edges.
        let bg: SIMD3<Double> = dark ? SIMD3(4, 4, 3) : SIMD3(252, 244, 246)
        // Light mode is the WEAKER of the two: on a pale page a strong field
        // tints the card backgrounds and drags muted text under the AA
        // threshold. --bg-grain-light does the rest of the dimming.
        let strength = dark ? 0.62 : 0.56
        let coreLift = dark ? 0.35 : 0.22

        // Domain warp: the noise is sampled at coordinates displaced by more
        // noise, which is what makes the shapes tendrilled and amorphous rather
        // than elliptical. Two of the three fbm calls per cell were spent here.
        //
        // The warp is built on a half-resolution lattice and interpolated. It
        // can be: three octaves at this scale put the warp's finest detail
        // across about a dozen cells, so sampling every other cell and
        // interpolating between is visually the same field for a quarter of the
        // work — and the warp was two thirds of the noise in the frame.
        let ww = W / 2 + 1, wh = H / 2 + 1
        var warpX = [Double](repeating: 0, count: ww * wh)
        var warpY = [Double](repeating: 0, count: ww * wh)
        for j in 0..<wh {
            let ny = (Double(j * 2) / Double(H)) * 3.1
            for i in 0..<ww {
                let nx = (Double(i * 2) / Double(W)) * 1.7
                warpX[j * ww + i] = Noise.fbm(nx * 1.25 + t, ny * 1.25)
                warpY[j * ww + i] = Noise.fbm(nx * 1.25 + 4.7, ny * 1.25 - t * 0.85)
            }
        }

        /// Bilinear read of a half-resolution lattice at full-resolution cell.
        func warp(_ grid: [Double], _ x: Int, _ y: Int) -> Double {
            let gx = Double(x) / 2, gy = Double(y) / 2
            let i0 = Int(gx), j0 = Int(gy)
            let i1 = min(i0 + 1, ww - 1), j1 = min(j0 + 1, wh - 1)
            let fx = gx - Double(i0), fy = gy - Double(j0)
            let a = grid[j0 * ww + i0], b = grid[j0 * ww + i1]
            let c = grid[j1 * ww + i0], d = grid[j1 * ww + i1]
            return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy
        }

        var px = [UInt8](repeating: 255, count: W * H * 4)
        var p = 0
        for y in 0..<H {
            let ny = (Double(y) / Double(H)) * 3.1
            for x in 0..<W {
                let nx = (Double(x) / Double(W)) * 1.7
                let wx = warp(warpX, x, y)
                let wy = warp(warpY, x, y)
                let v = Noise.fbm(nx + wx * 1.9 + t * 0.6, ny + wy * 1.9)

                let a = Noise.smoothstep(0.50, 0.74, v) * strength
                var out = bg
                if a > 0 {
                    let tt = Noise.smoothstep(0.50, 0.86, v)
                    var c: SIMD3<Double>
                    if tt < 0.5 {
                        c = stop0 + (stop1 - stop0) * (tt * 2)
                    } else {
                        c = stop1 + (stop2 - stop1) * ((tt - 0.5) * 2)
                    }
                    // A whisper of white lift at the crest for glow.
                    let core = Noise.smoothstep(0.78, 0.90, v) * coreLift
                    c += (white - c) * core
                    // Composite over the theme background; output is opaque.
                    out = bg + (c - bg) * a
                }
                px[p]     = UInt8(clamping: Int(out.x.rounded()))
                px[p + 1] = UInt8(clamping: Int(out.y.rounded()))
                px[p + 2] = UInt8(clamping: Int(out.z.rounded()))
                px[p + 3] = 255
                p += 4
            }
        }

        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: W, height: H,
                       bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }

}

/// Team colours run from Man City sky blue to Barca navy (#004D98) and PSG's
/// near-black (#004170). The bright end of the ramp has to actually be bright,
/// so the tint is lifted in HSB — hue and character survive, the mud doesn't.
private func washTint(_ c: Color) -> SIMD3<Double> {
    #if canImport(UIKit)
    var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    guard UIColor(c).getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
        return SIMD3<Double>(c.components)
    }
    let lifted = UIColor(hue: h,
                         saturation: min(s, 0.80),
                         brightness: max(b, 0.68),
                         alpha: 1)
    var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0
    lifted.getRed(&r, green: &g, blue: &bl, alpha: nil)
    return SIMD3(Double(r * 255), Double(g * 255), Double(bl * 255))
    #else
    return SIMD3<Double>(c.components)
    #endif
}

/// Exponential ease toward the current card's colour. Swapping the ramp stop
/// outright made the whole field jump on every swipe; this crossfades it over
/// about a second, which is what the web's lerped tint looks like.
private final class ColorEase {
    private var current: SIMD3<Double>? = nil
    private var lastTs: TimeInterval = 0

    func step(toward target: SIMD3<Double>, ts: TimeInterval) -> SIMD3<Double> {
        defer { lastTs = ts }
        guard let c = current else { current = target; return target }
        // Frame-rate independent: dt clamped so a backgrounded app doesn't
        // resume with one enormous step.
        let dt = min(0.25, max(0, ts - lastTs))
        let k = 1 - exp(-dt / 0.32)
        let next = c + (target - c) * k
        current = next
        return next
    }
}

/// Value noise shared by the field and the grain tile (ports of the web's
/// hash/fade/noise2/fbm).
private enum Noise {

    static func hash(_ ix: Int, _ iy: Int) -> Double {
        var n = UInt32(bitPattern: Int32(truncatingIfNeeded: ix) &* 0x27d4eb2d) ^ UInt32(bitPattern: Int32(truncatingIfNeeded: iy) &* 0x165667b1)
        n = (n ^ (n >> 15)) &* 0x2c1b3c6d
        n = (n ^ (n >> 12)) &* 0x297a2d39
        n ^= n >> 15
        return Double(n) / Double(UInt32.max)
    }
    static func fade(_ t: Double) -> Double { t * t * (3 - 2 * t) }
    static func noise2(_ x: Double, _ y: Double) -> Double {
        let ix = Int(floor(x)), iy = Int(floor(y))
        let fx = fade(x - Double(ix)), fy = fade(y - Double(iy))
        let a = hash(ix, iy), b = hash(ix + 1, iy)
        let c = hash(ix, iy + 1), d = hash(ix + 1, iy + 1)
        return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy
    }
    /// Three octaves, not four. The field is 64 cells wide, upscaled to the
    /// screen and then blurred by about one cell — the fourth octave carries
    /// the finest detail in the stack and that blur destroys it before it
    /// reaches a pixel, so it was costing a quarter of every fbm call for
    /// something nobody could see.
    static func fbm(_ x: Double, _ y: Double) -> Double {
        var v = 0.0, amp = 0.5, f = 1.0
        for _ in 0..<3 { v += amp * noise2(x * f, y * f); f *= 2; amp *= 0.5 }
        return v / 0.875   // amplitudes sum to 0.875; renormalise to ~[0,1]
    }
    static func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - e0) / (e1 - e0)))
        return t * t * (3 - 2 * t)
    }
}

/// Screen-resolution grain. It has to be its own layer rather than drawn into
/// the field: the field is 64px wide and upscaled, so grain painted there would
/// be magnified into blotches instead of masking the low-res.
private struct GrainOverlay: View {
    let opacity: Double

    var body: some View {
        #if canImport(UIKit)
        Image(uiImage: GrainOverlay.tile)
            .resizable(resizingMode: .tile)
            .opacity(opacity)
            .allowsHitTesting(false)
        #else
        Color.clear
        #endif
    }

    #if canImport(UIKit)
    /// Port of the web's `feTurbulence fractalNoise` tile. Built once:
    /// regenerating per frame makes the grain crawl, which reads as video noise
    /// rather than film grain.
    private static let tile: UIImage = {
        let n = 128
        var px = [UInt8](repeating: 0, count: n * n * 4)
        // Three octaves, like numOctaves='3'. Summing octaves is what keeps the
        // values bunched around mid — a flat random byte per pixel spans the
        // whole range and reads as television static instead of grain.
        func fractal(_ x: Double, _ y: Double, _ seed: Double) -> Double {
            var v = 0.0, amp = 0.5, f = 1.2   // baseFrequency 1.2
            for _ in 0..<3 {
                v += amp * Noise.noise2(x * f + seed, y * f + seed)
                f *= 2; amp *= 0.5
            }
            return v / 0.875
        }
        for iy in 0..<n {
            for ix in 0..<n {
                let x = Double(ix), y = Double(iy)
                let g = fractal(x, y, 0)
                // feTurbulence writes noise into the alpha channel too, so the
                // veil varies in strength as well as in tone.
                let a = fractal(x, y, 31.7)
                let grey = 255 * g
                let alpha = 255 * a
                let i = (iy * n + ix) * 4
                // Premultiplied: the grey has to be scaled by its own alpha.
                let v = UInt8(clamping: Int(grey * a))
                px[i] = v; px[i + 1] = v; px[i + 2] = v
                px[i + 3] = UInt8(clamping: Int(alpha))
            }
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData),
              let cg = CGImage(width: n, height: n,
                               bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                               provider: provider, decode: nil,
                               shouldInterpolate: false, intent: .defaultIntent)
        else { return UIImage() }
        // scale > 1 renders each noise pixel smaller than a point: a grainSize
        // below 1 gives a finer, tighter veil than the web's 1.2.
        return UIImage(cgImage: cg, scale: 1 / 0.7, orientation: .up)
    }()
    #endif
}

private extension Color {
    var components: [Double] {
        #if canImport(UIKit)
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return [Double(r * 255), Double(g * 255), Double(b * 255)]
        #else
        return [166, 190, 71]
        #endif
    }
}
