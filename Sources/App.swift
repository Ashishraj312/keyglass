import SwiftUI

@main
struct KeyglassApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model)
        } label: {
            Image(systemName: model.enabled ? "keyboard.fill" : "keyboard")
        }
        .menuBarExtraStyle(.window)
    }
}

struct PanelView: View {
    @ObservedObject var model: AppModel
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if !model.trusted { accessCard }
            section("Sound") { packs }
            section("Feel") { sliders }
            options
            footer
        }
        .padding(16)
        .frame(width: 330)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "keyboard.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(model.enabled ? Color.accentColor : .secondary)
                .frame(width: 34, height: 34)
                .glassEffect(.regular, in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text("Keyglass").font(.system(size: 14, weight: .semibold))
                Text(model.enabled ? "On · \(model.profile.name)" : "Paused")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            Spacer()
            Toggle("", isOn: $model.enabled.animation(.snappy))
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
    }

    private var accessCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Needs Accessibility").font(.system(size: 12, weight: .semibold))
                Text("To hear keys in every app.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Allow") { model.requestAccess() }
                .buttonStyle(.glassProminent).controlSize(.small)
        }
        .padding(10)
        .glassEffect(.regular.tint(.orange.opacity(0.18)), in: .rect(cornerRadius: 14))
    }

    // MARK: Sound packs

    private var packs: some View {
        GlassEffectContainer(spacing: 8) {
            LazyVGrid(columns: cols, spacing: 8) {
                ForEach(SwitchProfile.all) { p in
                    let on = p.id == model.profileID
                    Button {
                        if on { model.playPreview() } else { withAnimation(.snappy) { model.profileID = p.id } }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: p.symbol).font(.system(size: 16, weight: .medium))
                                .foregroundStyle(on ? Color.accentColor : .primary.opacity(0.75))
                                .symbolEffect(.bounce, value: on)
                            Text(p.name).font(.system(size: 11, weight: on ? .semibold : .regular))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(on ? .regular.tint(Color.accentColor.opacity(0.28)).interactive()
                                    : .regular.interactive(),
                                 in: .rect(cornerRadius: 14))
                }
            }
        }
    }

    // MARK: Sliders

    private var sliders: some View {
        VStack(spacing: 10) {
            sliderRow(low: "speaker.fill", high: "speaker.wave.3.fill", value: $model.volume, range: 0...1)
            sliderRow(low: "dial.low.fill", high: "dial.high.fill", value: $model.tone, range: -1...1, label: "Tone")
        }
        .padding(12)
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
    }

    private func sliderRow(low: String, high: String, value: Binding<Double>, range: ClosedRange<Double>, label: String? = nil) -> some View {
        HStack(spacing: 10) {
            Image(systemName: low).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
            Slider(value: value, in: range).controlSize(.small)
            Image(systemName: high).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 18)
        }
        .help(label ?? "Volume")
    }

    // MARK: Options

    private var options: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                chip("Dynamic", "waveform.path", $model.dynamics, "Faster typing hits harder")
                chip("Spatial", "headphones", $model.spatial, "Keys pan left to right like a real keyboard")
                chip("Release", "arrow.up.square", $model.release, "Play the softer upstroke sound")
                chip("Login", "power", $model.launchAtLogin, "Open Keyglass when you log in")
            }
        }
    }

    private func chip(_ title: String, _ symbol: String, _ on: Binding<Bool>, _ help: String) -> some View {
        Button { withAnimation(.snappy) { on.wrappedValue.toggle() } } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                Text(title).font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(on.wrappedValue ? Color.accentColor : .secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(on.wrappedValue ? .regular.tint(Color.accentColor.opacity(0.22)).interactive()
                                     : .regular.interactive(),
                     in: .capsule)
        .help(help)
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            Label {
                Text("\(model.keysToday.formatted()) keys today")
                    .contentTransition(.numericText())
            } icon: {
                Circle().fill(tierColor).frame(width: 6, height: 6)
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(.glass).controlSize(.small)
                .keyboardShortcut("q")
        }
    }

    private var tierColor: Color {
        guard model.enabled else { return .secondary }
        switch model.lastTier { case .soft: return .green; case .medium: return .yellow; case .hard: return .orange }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                .padding(.leading, 4)
            content()
        }
    }
}
