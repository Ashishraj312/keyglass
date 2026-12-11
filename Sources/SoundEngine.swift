import AVFoundation

final class SoundEngine {
    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var next = 0
    private let format = AVAudioFormat(standardFormatWithSampleRate: Synth.sampleRate, channels: 1)!
    private var bank: [Int: [AVAudioPCMBuffer]] = [:]
    private var idleTimer: Timer?
    private var generation = 0
    static let variants = 5

    init() {
        for _ in 0..<16 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: format)
            players.append(p)
        }
        engine.prepare()
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.restart()
        }
    }

    private func key(_ g: KeyGroup, _ t: Tier, _ up: Bool) -> Int { g.rawValue * 100 + t.rawValue * 10 + (up ? 1 : 0) }

    /// Renders the whole bank for a profile off the main thread, then swaps it in.
    func load(_ profile: SwitchProfile, tone: Double, completion: (() -> Void)? = nil) {
        generation += 1
        let gen = generation
        let fmt = format
        DispatchQueue.global(qos: .userInitiated).async {
            var newBank: [Int: [AVAudioPCMBuffer]] = [:]
            for g in KeyGroup.allCases {
                for t in Tier.allCases {
                    for up in [false, true] {
                        newBank[self.key(g, t, up)] = (0..<SoundEngine.variants).map { v in
                            let s = Synth.render(profile, group: g, tier: t, up: up, seed: UInt64(v + 1), tone: tone)
                            let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(s.count))!
                            buf.frameLength = AVAudioFrameCount(s.count)
                            s.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: s.count) }
                            return buf
                        }
                    }
                }
            }
            DispatchQueue.main.async {
                guard gen == self.generation else { return }
                self.bank = newBank
                completion?()
            }
        }
    }

    func play(_ g: KeyGroup, _ t: Tier, up: Bool, volume: Float, pan: Float) {
        guard let buf = bank[key(g, t, up)]?.randomElement() else { return }
        if !engine.isRunning { try? engine.start() }
        let p = players[next]
        next = (next + 1) % players.count
        p.stop()
        p.volume = volume
        p.pan = pan
        p.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        p.play()
        scheduleIdle()
    }

    /// Let the audio device sleep when you stop typing.
    private func scheduleIdle() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 90, repeats: false) { [weak self] _ in
            self?.engine.pause()
        }
    }

    private func restart() {
        engine.stop()
        for p in players { engine.connect(p, to: engine.mainMixerNode, format: format) }
        engine.prepare()
    }
}
