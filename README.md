# Keyglass

Mechanical keyboard sounds for your Mac, in a minimal Liquid Glass menu bar panel.

Every keystroke, in every app, sounds like a manual typewriter — the type bar strike, the carriage stepping along, and the carriage sliding back when you press Return. No bass. All sounds are synthesized, no recorded samples.

## Features

- **Typewriter** (default) and **Vintage** — metal strike and ring; Return slides the carriage back
- **Crisp** — a short ASMR click if you want something quieter
- **Dynamic** — faster typing hits harder (soft / medium / hard)
- **Spatial** — keys pan left to right like a real keyboard
- **Release** — softer upstroke sound when you let go of a key
- **Space, Delete and Return** each have their own typewriter sound
- **Open at login**, a daily key counter, and the audio sleeps after 90 s of no typing

## Requirements

- macOS 26 or later (uses Liquid Glass)
- Apple Silicon
- Xcode Command Line Tools (`xcode-select --install`)

## Build & run

```bash
./build.sh
open Keyglass.app
```

Click the keyboard icon in the menu bar, then **Allow** to grant Accessibility access so Keyglass can hear keys in other apps. Keyglass only uses key codes to choose a sound; it never records or sends what you type.

> The app is ad-hoc signed, so macOS asks for Accessibility access again after each rebuild. For **Open at login**, move `Keyglass.app` into `/Applications` first.

## Code

| File | What it does |
| --- | --- |
| `Sources/Synth.swift` | Switch profiles and the sound synthesizer |
| `Sources/SoundEngine.swift` | AVAudioEngine playback with a pool of voices |
| `Sources/AppModel.swift` | Settings, key listening, dynamics, spatial panning |
| `Sources/App.swift` | Menu bar app and the glass panel UI |
