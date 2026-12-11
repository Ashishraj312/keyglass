import Foundation

// MARK: - Sound model
//
// A close-mic'd keystroke, ASMR style. No bass: everything sits above ~900 Hz.
//   tick   – the keycap being touched / the stem starting to move (tiny, airy)
//   click  – the bottom-out: a short band-passed noise burst
//   ring   – a few milliseconds of plastic resonance after the click

enum KeyGroup: Int, CaseIterable { case key, space, enter, delete }
enum Tier: Int, CaseIterable { case soft, medium, hard }

struct SwitchProfile: Identifiable, Equatable {
    let id: String
    let name: String
    let symbol: String
    var center: Double        // click band center (Hz)
    var q: Double             // click bandwidth
    var clickDecay: Double    // seconds
    var tick: Double          // pre-click tick level
    var rings: [Double]       // plastic resonances (Hz)
    var ringDecay: Double
    var ring: Double          // resonance level
    var air: Double           // top-end lowpass (Hz)
    var bump: Double = 0      // tactile bump click level (between tick and click)
    var typewriter: TypewriterVoice? = nil

    static let all: [SwitchProfile] = [
        SwitchProfile(id: "typewriter", name: "Typewriter", symbol: "doc.text.fill",
                      center: 0, q: 1, clickDecay: 0, tick: 0, rings: [], ringDecay: 0, ring: 0, air: 0,
                      typewriter: .classic),
        SwitchProfile(id: "vintage", name: "Vintage", symbol: "clock.fill",
                      center: 0, q: 1, clickDecay: 0, tick: 0, rings: [], ringDecay: 0, ring: 0, air: 0,
                      typewriter: .vintage),
        SwitchProfile(id: "crisp", name: "Crisp", symbol: "sparkle",
                      center: 4200, q: 1.1, clickDecay: 0.0022, tick: 0.35,
                      rings: [2950, 4150, 5700], ringDecay: 0.006, ring: 0.35, air: 12_000),
    ]
}

struct SplitMix {
    var state: UInt64
    mutating func next() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }
}

/// RBJ biquad filter.
struct Biquad {
    var b0 = 0.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
    var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

    enum Kind { case lowpass, highpass, bandpass }

    init(_ kind: Kind, f: Double, q: Double, sr: Double) {
        let w = 2 * .pi * min(f, sr * 0.45) / sr
        let c = cos(w), al = sin(w) / (2 * q)
        let a0 = 1 + al
        switch kind {
        case .lowpass:  b0 = (1 - c) / 2; b1 = 1 - c;    b2 = (1 - c) / 2
        case .highpass: b0 = (1 + c) / 2; b1 = -(1 + c); b2 = (1 + c) / 2
        case .bandpass: b0 = al;          b1 = 0;        b2 = -al
        }
        b0 /= a0; b1 /= a0; b2 /= a0
        a1 = -2 * c / a0; a2 = (1 - al) / a0
    }

    mutating func run(_ x: Double) -> Double {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x; y2 = y1; y1 = y
        return y
    }
}

enum Synth {
    static let sampleRate = 48_000.0

    static func render(_ p: SwitchProfile, group: KeyGroup, tier: Tier, up: Bool, seed: UInt64) -> [Float] {
        if let tw = p.typewriter { return Typewriter.render(tw, group: group, tier: tier, up: up, seed: seed) }
        var rng = SplitMix(state: seed &* 7919 &+ UInt64(group.rawValue * 31 + tier.rawValue * 7 + (up ? 1 : 0)))
        let sr = sampleRate
        let t = tier.rawValue

        // Bigger keys sit a touch lower and ring a touch longer (still no bass).
        let groupPitch = [1.0, 0.82, 0.9, 0.94][group.rawValue]
        let groupRing = [1.0, 1.6, 1.3, 1.15][group.rawValue]
        let jitter = 1 + (rng.next() * 2 - 1) * 0.05
        let bright = [0.82, 1.0, 1.12][t] * jitter * groupPitch * (up ? 1.15 : 1)

        let n = Int(0.07 * groupRing * sr)
        var out = [Double](repeating: 0, count: n)

        func burst(at start: Int, amp: Double, decay: Double, f: Double, q: Double) {
            var bp = Biquad(.bandpass, f: f, q: q, sr: sr)
            let len = min(n - start, Int(decay * 10 * sr))
            guard start >= 0, len > 0 else { return }
            for i in 0..<len {
                let env = exp(-Double(i) / sr / decay)
                out[start + i] += bp.run(rng.next() * 2 - 1) * amp * env
            }
        }

        // Time from first touch to bottom-out: harder presses travel faster.
        let travel = Int([0.009, 0.0055, 0.0035][t] * (0.85 + rng.next() * 0.3) * (up ? 0.7 : 1) * sr)
        let tickAt = 0, clickAt = travel

        // 1. tick
        burst(at: tickAt, amp: p.tick * (up ? 0.6 : 1), decay: 0.0006, f: 6500 * bright, q: 0.8)
        // 2. tactile bump (key-down only)
        if p.bump > 0, !up {
            burst(at: travel / 2, amp: p.bump * [0.6, 0.8, 1][t], decay: 0.0012, f: p.center * 0.9 * bright, q: 1.4)
        }
        // 3. bottom-out click (or top-out on release)
        let clickAmp = [0.6, 0.85, 1.0][t] * (up ? 0.55 : 1)
        burst(at: clickAt, amp: clickAmp * 3, decay: p.clickDecay * (up ? 0.7 : 1), f: p.center * bright, q: p.q)
        // 4. plastic ring
        for f in p.rings {
            var phase = rng.next() * 2 * .pi
            let fr = f * bright * (1 + (rng.next() - 0.5) * 0.04)
            let dec = p.ringDecay * groupRing * (up ? 0.6 : 1)
            let amp = p.ring * clickAmp * (0.7 + rng.next() * 0.6) / Double(p.rings.count)
            for i in clickAt..<n {
                let tt = Double(i - clickAt) / sr
                phase += 2 * .pi * fr / sr
                out[i] += sin(phase) * amp * (1 - exp(-tt / 0.0003)) * exp(-tt / dec)
            }
        }
        // 5. stabilizer whisper on big keys
        if group == .space || group == .enter {
            burst(at: clickAt + Int(0.002 * sr), amp: 0.25 * clickAmp, decay: 0.006, f: 3800, q: 0.7)
        }

        // Shape: remove everything below ~900 Hz, soften the very top.
        var hp1 = Biquad(.highpass, f: 900, q: 0.707, sr: sr)
        var hp2 = Biquad(.highpass, f: 900, q: 0.707, sr: sr)
        var lp = Biquad(.lowpass, f: p.air * (up ? 1.1 : 1), q: 0.707, sr: sr)
        for i in 0..<n { out[i] = lp.run(hp2.run(hp1.run(out[i]))) }

        let peak = out.reduce(0) { max($0, abs($1)) }
        let target = [0.45, 0.68, 0.85][t] * (up ? 0.5 : 1)
        let scale = peak > 0 ? target / peak : 0
        let fade = Int(0.004 * sr)
        return out.enumerated().map { i, x in
            var y = x * scale
            if i > n - fade { y *= Double(n - i) / Double(fade) }
            return Float(y)
        }
    }
}
