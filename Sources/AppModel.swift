import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    private let d = UserDefaults.standard
    let sound = SoundEngine()

    @Published var enabled: Bool { didSet { d.set(enabled, forKey: "enabled") } }
    @Published var profileID: String { didSet { d.set(profileID, forKey: "profile"); reload(preview: true) } }
    @Published var volume: Double { didSet { d.set(volume, forKey: "volume") } }
    @Published var tone: Double { didSet { d.set(tone, forKey: "tone"); toneChanged() } }
    @Published var dynamics: Bool { didSet { d.set(dynamics, forKey: "dynamics") } }
    @Published var spatial: Bool { didSet { d.set(spatial, forKey: "spatial") } }
    @Published var release: Bool { didSet { d.set(release, forKey: "release") } }
    @Published var launchAtLogin: Bool { didSet { setLogin(launchAtLogin) } }
    @Published var trusted = AXIsProcessTrusted()
    @Published var keysToday: Int
    @Published var lastTier: Tier = .medium

    var profile: SwitchProfile { SwitchProfile.all.first { $0.id == profileID } ?? SwitchProfile.all[0] }

    private var monitors: [Any] = []
    private var lastDown = Date.distantPast
    private var lastFlags: NSEvent.ModifierFlags = []
    private var trustTimer: Timer?
    private var toneWork: DispatchWorkItem?

    init() {
        d.register(defaults: ["enabled": true, "profile": "thock", "volume": 0.6, "tone": 0.0,
                              "dynamics": true, "spatial": true, "release": true])
        enabled = d.bool(forKey: "enabled")
        profileID = d.string(forKey: "profile") ?? "thock"
        volume = d.double(forKey: "volume")
        tone = d.double(forKey: "tone")
        dynamics = d.bool(forKey: "dynamics")
        spatial = d.bool(forKey: "spatial")
        release = d.bool(forKey: "release")
        launchAtLogin = SMAppService.mainApp.status == .enabled
        keysToday = d.string(forKey: "statsDay") == Self.today ? d.integer(forKey: "statsCount") : 0

        reload(preview: false)
        installMonitors()
        if !trusted { watchTrust() }
    }

    // MARK: Sounds

    private func reload(preview: Bool) {
        sound.load(profile, tone: tone) { [weak self] in if preview { self?.playPreview() } }
    }

    private func toneChanged() {
        toneWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.reload(preview: true) }
        toneWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    func playPreview() {
        let seq: [(Double, KeyGroup, Tier, UInt16)] = [
            (0, .key, .medium, 4), (0.09, .key, .hard, 31), (0.19, .key, .medium, 37),
            (0.27, .key, .soft, 2), (0.42, .space, .medium, 49), (0.6, .enter, .hard, 36)]
        for (t, g, tier, code) in seq {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
                guard let self else { return }
                self.sound.play(g, tier, up: false, volume: Float(self.volume), pan: self.pan(code))
                if self.release {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                        self.sound.play(g, .soft, up: true, volume: Float(self.volume), pan: self.pan(code))
                    }
                }
            }
        }
    }

    // MARK: Keyboard

    private func installMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        let mask: NSEvent.EventTypeMask = [.keyDown, .keyUp, .flagsChanged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.handle(e) }
        }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.handle(e) }
            return e
        }) { monitors.append(l) }
    }

    private func handle(_ e: NSEvent) {
        guard enabled else { return }
        switch e.type {
        case .keyDown:
            guard !e.isARepeat else { return }
            down(e.keyCode)
        case .keyUp:
            guard release else { return }
            sound.play(group(e.keyCode), .soft, up: true, volume: Float(volume), pan: pan(e.keyCode))
        case .flagsChanged:
            let f = e.modifierFlags.intersection([.shift, .command, .option, .control, .capsLock])
            let pressed = f.rawValue.nonzeroBitCount > lastFlags.rawValue.nonzeroBitCount
            lastFlags = f
            if pressed { down(e.keyCode) }
            else if release { sound.play(.key, .soft, up: true, volume: Float(volume), pan: pan(e.keyCode)) }
        default: break
        }
    }

    private func down(_ code: UInt16) {
        let now = Date()
        let dt = now.timeIntervalSince(lastDown)
        lastDown = now
        var tier: Tier = .medium
        if dynamics {
            // Faster typing hits harder; a little randomness keeps it human.
            tier = dt < 0.12 ? .hard : dt < 0.3 ? .medium : .soft
            if Double.random(in: 0...1) < 0.15 { tier = Tier(rawValue: min(tier.rawValue + 1, 2))! }
        }
        let g = group(code)
        if dynamics, g != .key, tier == .soft { tier = .medium }
        lastTier = tier
        sound.play(g, tier, up: false, volume: Float(volume), pan: pan(code))
        count()
    }

    private func group(_ code: UInt16) -> KeyGroup {
        switch code {
        case 49: return .space
        case 36, 76: return .enter
        case 51, 117: return .delete
        default: return .key
        }
    }

    private static let column: [UInt16: Double] = {
        let rows: [[UInt16]] = [
            [50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24, 51],
            [48, 12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42],
            [57, 0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39, 36],
            [56, 6, 7, 8, 9, 11, 45, 46, 43, 47, 44, 60],
            [63, 59, 58, 55, 49, 54, 61, 123, 126, 125, 124]]
        var m: [UInt16: Double] = [:]
        for r in rows { for (i, c) in r.enumerated() { m[c] = Double(i) / Double(r.count - 1) } }
        m[49] = 0.5
        return m
    }()

    private func pan(_ code: UInt16) -> Float {
        guard spatial, let c = Self.column[code] else { return 0 }
        return Float((c - 0.5) * 0.9)
    }

    // MARK: Stats

    private static var today: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }

    private func count() {
        let day = Self.today
        if d.string(forKey: "statsDay") != day { d.set(day, forKey: "statsDay"); keysToday = 0 }
        keysToday += 1
        d.set(keysToday, forKey: "statsCount")
    }

    // MARK: Permissions & login

    func requestAccess() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        watchTrust()
    }

    private func watchTrust() {
        trustTimer?.invalidate()
        trustTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, AXIsProcessTrusted() else { return }
                t.invalidate()
                self.trusted = true
                self.installMonitors()
            }
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Keyglass: login item change failed: \(error)")
        }
    }
}
