import Foundation

// A manual typewriter, close-mic'd.
//   key    – lever tick → type bar strikes the platen (hard clack + metal ring) → escapement tick
//   space  – no strike, just the escapement / carriage step
//   delete – backspace ratchet
//   return – carriage bell + ratchet zip of the carriage sliding back + end thunk

struct TypewriterVoice: Equatable {
    var strike: Double          // strike band center (Hz)
    var metal: [Double]         // type bar ring partials (Hz)
    var metalDecay: Double      // seconds
    var metalLevel: Double
    var body: [Double]          // platen/frame resonance (Hz)
    var travel: Double          // key press → strike (s)
    var escapement: Double      // strike → carriage tick (s)
    var bell: Double            // bell fundamental (Hz)
    var lowCut: Double          // remove everything below this (Hz)
    var rattle: Double          // loose-metal noise after the strike

    static let classic = TypewriterVoice(
        strike: 2600, metal: [1870, 2740, 3960, 5180], metalDecay: 0.045, metalLevel: 0.55,
        body: [720, 1150], travel: 0.011, escapement: 0.022, bell: 2350, lowCut: 450, rattle: 0.12)

    static let vintage = TypewriterVoice(
        strike: 2100, metal: [1460, 2230, 3310, 4420], metalDecay: 0.08, metalLevel: 0.75,
        body: [640, 980], travel: 0.014, escapement: 0.028, bell: 1980, lowCut: 380, rattle: 0.28)
}

enum Typewriter {
    static let sr = Synth.sampleRate

    static func render(_ v: TypewriterVoice, group: KeyGroup, tier: Tier, up: Bool, seed: UInt64) -> [Float] {
        var rng = SplitMix(state: seed &* 104_729 &+ UInt64(group.rawValue * 31 + tier.rawValue * 7 + (up ? 1 : 0)))
        let t = tier.rawValue
        let force = [0.6, 0.85, 1.0][t]
        let bright = [0.88, 1.0, 1.1][t] * (1 + (rng.next() * 2 - 1) * 0.04)

        let seconds: Double
        if up { seconds = 0.05 }
        else {
            switch group {
            case .enter: seconds = 0.95
            case .space, .delete: seconds = 0.09
            case .key: seconds = 0.11 + v.metalDecay * 1.5
            }
        }
        let n = Int(seconds * sr)
        var out = [Double](repeating: 0, count: n)

        func noise(at start: Int, amp: Double, decay: Double, f: Double, q: Double) {
            guard start >= 0, start < n else { return }
            var bp = Biquad(.bandpass, f: f, q: q, sr: sr)
            let len = min(n - start, Int(decay * 10 * sr))
            for i in 0..<len {
                out[start + i] += bp.run(rng.next() * 2 - 1) * amp * exp(-Double(i) / sr / decay)
            }
        }
        func tone(at start: Int, f: Double, amp: Double, decay: Double, attack: Double = 0.0002) {
            guard start >= 0, start < n else { return }
            var ph = rng.next() * 2 * .pi
            for i in start..<n {
                let tt = Double(i - start) / sr
                if tt > decay * 8 { break }
                ph += 2 * .pi * f / sr
                out[i] += sin(ph) * amp * (1 - exp(-tt / attack)) * exp(-tt / decay)
            }
        }
        func click(at start: Int, amp: Double, f: Double, decay: Double = 0.0015) {
            noise(at: start, amp: amp * 3, decay: decay, f: f, q: 0.9)
            if start >= 0, start < n { out[start] += amp * 0.5 }   // tiny impulse = sharp edge
        }

        if up {
            // Key and type bar falling back: a light double tick.
            click(at: 0, amp: 0.35 * force, f: 3600 * bright)
            click(at: Int(0.006 * sr), amp: 0.2 * force, f: 2800 * bright)
        } else {
            switch group {
            case .key:
                let strikeAt = Int(v.travel * [1.25, 1.0, 0.8][t] * (0.9 + rng.next() * 0.2) * sr)
                click(at: 0, amp: 0.18, f: 3400 * bright)                                   // lever
                click(at: strikeAt, amp: 1.0 * force, f: v.strike * bright, decay: 0.0018)  // slug hits platen
                noise(at: strikeAt, amp: 0.6 * force, decay: 0.0005, f: 6000 * bright, q: 0.6) // edge
                for f in v.body { tone(at: strikeAt, f: f * bright, amp: 0.35 * force, decay: 0.012) }
                // Each type bar rings a little differently.
                for (i, f) in v.metal.enumerated() {
                    let fr = f * bright * (1 + (rng.next() - 0.5) * 0.08)
                    let amp = v.metalLevel * force * (0.6 + rng.next() * 0.8) / Double(i + 1).squareRoot() / 2
                    tone(at: strikeAt, f: fr, amp: amp, decay: v.metalDecay * (1 - Double(i) * 0.15))
                }
                if v.rattle > 0 { noise(at: strikeAt + Int(0.004 * sr), amp: v.rattle * force, decay: 0.015, f: 4200, q: 0.8) }
                click(at: strikeAt + Int(v.escapement * sr), amp: 0.3 * force, f: 4500)        // carriage steps
            case .space:
                click(at: 0, amp: 0.25 * force, f: 2400)
                click(at: Int(0.012 * sr), amp: 0.55 * force, f: 3800 * bright)
                noise(at: Int(0.013 * sr), amp: 0.15, decay: 0.012, f: 2600, q: 0.8)
            case .delete:
                for k in 0..<2 { click(at: Int(Double(k) * 0.009 * sr), amp: [0.5, 0.7][k] * force, f: 3200 * bright) }
            case .enter:
                // Bell
                let ratios = [1.0, 2.32, 4.25, 6.63]
                let levels = [0.55, 0.3, 0.16, 0.08]
                let decays = [0.55, 0.3, 0.15, 0.08]
                for k in ratios.indices {
                    tone(at: 0, f: v.bell * ratios[k], amp: levels[k] * force, decay: decays[k], attack: 0.0004)
                }
                click(at: 0, amp: 0.4, f: 5000)
                // Carriage zip: ratchet ticks that speed up, then the stop.
                var pos = 0.11
                var gap = 0.022
                for _ in 0..<16 {
                    click(at: Int(pos * sr), amp: 0.22 * (0.8 + rng.next() * 0.4), f: 3900 + rng.next() * 900)
                    pos += gap * (0.9 + rng.next() * 0.2)
                    gap = max(0.009, gap * 0.9)
                }
                noise(at: Int(0.11 * sr), amp: 0.06, decay: pos - 0.11, f: 3000, q: 0.5)        // slide
                click(at: Int((pos + 0.01) * sr), amp: 0.9 * force, f: 2200, decay: 0.003)      // carriage stop
                tone(at: Int((pos + 0.01) * sr), f: 980, amp: 0.25, decay: 0.02)
            }
        }

        // No bass: cut below lowCut, roll off harsh top.
        var hp1 = Biquad(.highpass, f: v.lowCut, q: 0.707, sr: sr)
        var hp2 = Biquad(.highpass, f: v.lowCut, q: 0.707, sr: sr)
        var lp = Biquad(.lowpass, f: 11_000, q: 0.707, sr: sr)
        for i in 0..<n { out[i] = lp.run(hp2.run(hp1.run(out[i]))) }

        let peak = out.reduce(0) { max($0, abs($1)) }
        let target = [0.5, 0.72, 0.88][t] * (up ? 0.4 : 1) * (group == .enter && !up ? 0.8 : 1)
        let scale = peak > 0 ? target / peak : 0
        let fade = Int(0.008 * sr)
        return out.enumerated().map { i, x in
            var y = tanh(x * scale * 1.2) / tanh(1.2)
            if i > n - fade { y *= Double(n - i) / Double(fade) }
            return Float(y)
        }
    }
}
