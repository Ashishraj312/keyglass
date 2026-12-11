import Foundation

// MARK: - Sound model
//
// Every switch sound is synthesized (no recorded samples):
//   click  – filtered noise burst (the stem / click jacket)
//   body   – decaying resonant partials (keycap + case)
//   thump  – low bottom-out hit
//   rattle – band-passed noise tail (stabilizers / metal)

enum KeyGroup: Int, CaseIterable { case key, space, enter, delete }
enum Tier: Int, CaseIterable { case soft, medium, hard }

struct Partial { var freq: Double; var decay: Double; var amp: Double }

struct SwitchProfile: Identifiable, Equatable {
    static func == (a: SwitchProfile, b: SwitchProfile) -> Bool { a.id == b.id }

    let id: String
    let name: String
    let symbol: String
    var body: [Partial]
    var click: Double
    var clickDecay: Double
    var clickCut: Double
    var secondClick: Double = 0
    var secondDelay: Double = 0
    var thump: Partial? = nil
    var glide: Double = 1        // final pitch ratio (1 = no glide)
    var glideTime: Double = 0.01
    var rattle: Double = 0
    var rattleDecay: Double = 0.02
    var length: Double = 0.16

    static let all: [SwitchProfile] = [
        SwitchProfile(id: "thock", name: "Thock", symbol: "circle.bottomhalf.filled",
                      body: [Partial(freq: 150, decay: 0.034, amp: 1), Partial(freq: 315, decay: 0.02, amp: 0.45), Partial(freq: 640, decay: 0.01, amp: 0.15)],
                      click: 0.35, clickDecay: 0.003, clickCut: 2600,
                      thump: Partial(freq: 82, decay: 0.026, amp: 0.6)),
        SwitchProfile(id: "cream", name: "Cream", symbol: "drop.fill",
                      body: [Partial(freq: 245, decay: 0.024, amp: 1), Partial(freq: 495, decay: 0.014, amp: 0.4), Partial(freq: 1120, decay: 0.007, amp: 0.18)],
                      click: 0.55, clickDecay: 0.0028, clickCut: 4200,
                      thump: Partial(freq: 110, decay: 0.02, amp: 0.35)),
        SwitchProfile(id: "tactile", name: "Tactile", symbol: "hand.tap.fill",
                      body: [Partial(freq: 305, decay: 0.02, amp: 0.9), Partial(freq: 720, decay: 0.011, amp: 0.35)],
                      click: 0.8, clickDecay: 0.003, clickCut: 6000,
                      secondClick: 0.25, secondDelay: 0.006,
                      thump: Partial(freq: 120, decay: 0.018, amp: 0.35)),
        SwitchProfile(id: "clicky", name: "Clicky", symbol: "bolt.fill",
                      body: [Partial(freq: 430, decay: 0.014, amp: 0.55), Partial(freq: 930, decay: 0.009, amp: 0.3)],
                      click: 1.6, clickDecay: 0.0022, clickCut: 9500,
                      secondClick: 1.1, secondDelay: 0.009,
                      thump: Partial(freq: 140, decay: 0.015, amp: 0.25)),
        SwitchProfile(id: "typewriter", name: "Typewriter", symbol: "doc.text.fill",
                      body: [Partial(freq: 1180, decay: 0.06, amp: 0.5), Partial(freq: 1735, decay: 0.05, amp: 0.35),
                             Partial(freq: 2660, decay: 0.04, amp: 0.25), Partial(freq: 3410, decay: 0.03, amp: 0.2)],
                      click: 1.5, clickDecay: 0.004, clickCut: 8000,
                      thump: Partial(freq: 92, decay: 0.03, amp: 0.65),
                      rattle: 0.35, rattleDecay: 0.04, length: 0.24),
        SwitchProfile(id: "bubble", name: "Bubble", symbol: "bubble.fill",
                      body: [Partial(freq: 620, decay: 0.03, amp: 1), Partial(freq: 1240, decay: 0.012, amp: 0.12)],
                      click: 0.2, clickDecay: 0.002, clickCut: 3000,
                      glide: 0.45, glideTime: 0.012),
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

enum Synth {
    static let sampleRate = 48_000.0

    static func render(_ p: SwitchProfile, group: KeyGroup, tier: Tier, up: Bool, seed: UInt64, tone: Double) -> [Float] {
        var rng = SplitMix(state: seed &* 7919 &+ UInt64(group.rawValue * 31 + tier.rawValue * 7 + (up ? 1 : 0)))
        let sr = sampleRate
        let g = group.rawValue, t = tier.rawValue

        let groupPitch = [1.0, 0.7, 0.85, 0.92][g]
        let groupDecay = [1.0, 1.7, 1.3, 1.15][g]
        let tierAmp = [0.55, 0.8, 1.0][t]
        let tierBright = [0.6, 0.85, 1.2][t]
        let toneMul = pow(2.0, tone * 0.6)
        let jitter = 1 + (rng.next() * 2 - 1) * 0.04
        let pitch = groupPitch * toneMul * jitter * (up ? 1.2 : 1)

        let n = Int(p.length * groupDecay * (up ? 0.6 : 1) * sr)
        var out = [Double](repeating: 0, count: n)

        // Click: band-limited noise burst
        let cut = min(p.clickCut * tierBright * toneMul, 16_000)
        let aLP = 1 - exp(-2 * .pi * cut / sr)
        let aHP = 1 - exp(-2 * .pi * 350 * toneMul / sr)
        func addNoise(start: Int, amp: Double, decay: Double, lpA: Double, hpA: Double) {
            var lp = 0.0, hp = 0.0
            let len = min(n - start, Int(decay * 8 * sr))
            guard len > 0 else { return }
            for i in 0..<len {
                let w = rng.next() * 2 - 1
                lp += lpA * (w - lp)
                hp += hpA * (lp - hp)
                out[start + i] += (lp - hp) * amp * exp(-Double(i) / sr / decay)
            }
        }
        let clickAmp = p.click * 2.2 * tierAmp * tierBright * (up ? 0.5 : 1)
        addNoise(start: 0, amp: clickAmp, decay: p.clickDecay, lpA: aLP, hpA: aHP)
        if p.secondClick > 0 {
            let d = Int(p.secondDelay * (up ? 0.6 : 1) * jitter * sr)
            addNoise(start: d, amp: p.secondClick * 2.2 * tierAmp * tierBright * (up ? 0.7 : 1), decay: p.clickDecay * 0.8, lpA: aLP, hpA: aHP)
        }

        // Body: resonant partials
        let bodyScale = (up ? 0.35 : 1.0) * tierAmp
        for v in p.body {
            var phase = rng.next() * 2 * .pi
            let f0 = v.freq * pitch * (1 + (rng.next() - 0.5) * 0.02)
            let dec = v.decay * groupDecay * (up ? 0.6 : 1)
            let amp = v.amp * bodyScale * (0.9 + rng.next() * 0.2)
            for i in 0..<n {
                let tt = Double(i) / sr
                let f = p.glide == 1 ? f0 : f0 * (p.glide + (1 - p.glide) * exp(-tt / p.glideTime))
                phase += 2 * .pi * f / sr
                let env = (1 - exp(-tt / 0.0004)) * exp(-tt / dec)
                out[i] += sin(phase) * env * amp
            }
        }

        // Bottom-out thump (key down only)
        if let th = p.thump, !up {
            var phase = 0.0
            let f0 = th.freq * groupPitch * pow(2.0, tone * 0.3)
            let amp = th.amp * tierAmp * (0.7 + 0.25 * Double(t))
            for i in 0..<n {
                let tt = Double(i) / sr
                phase += 2 * .pi * f0 * (1 + 0.6 * exp(-tt / 0.004)) / sr
                out[i] += sin(phase) * (1 - exp(-tt / 0.0008)) * exp(-tt / (th.decay * groupDecay)) * amp
            }
        }

        // Rattle (stabilizers on big keys, springs on typewriter)
        let rattle = p.rattle + (group == .space ? 0.3 : group == .enter ? 0.12 : 0)
        if rattle > 0 {
            let rl = 1 - exp(-2 * .pi * 5000 * toneMul / sr)
            let rh = 1 - exp(-2 * .pi * 1800 * toneMul / sr)
            addNoise(start: Int(0.003 * sr), amp: rattle * tierAmp * (up ? 0.6 : 1), decay: p.rattleDecay * groupDecay, lpA: rl, hpA: rh)
        }

        // Normalize per tier, soft-clip, fade out
        let peak = out.reduce(0) { max($0, abs($1)) }
        let target = [0.42, 0.68, 0.9][t] * (up ? 0.45 : 1)
        let scale = peak > 0 ? target / peak : 0
        let fade = Int(0.006 * sr)
        return out.enumerated().map { i, x in
            var y = tanh(x * scale * 1.3) / tanh(1.3)
            if i > n - fade { y *= Double(n - i) / Double(fade) }
            return Float(y)
        }
    }
}
