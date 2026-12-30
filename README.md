# KokoroVoice v2.0 — Native Mac Edition (`neural-voice-macos`)

**100% native, 100% offline Apple Silicon neural System Voice for macOS.**

Zero Python, zero local HTTP servers, zero network entitlements, zero cross-platform compromises. Built exclusively in Swift with **MLX / Metal** inside a genuine macOS `AVSpeechSynthesisProviderAudioUnit` (`ausp/kkro/Vicn`) so **Spoken Content, VoiceOver, `say`, and every `AVSpeechSynthesizer` app** speak with ultra-low-latency, studio-grade neural voices.

## Highlights

- **9 Registered macOS System Voices**:
  - **Kokoro Heart Natural** (`0.72 af_heart + 0.28 af_bella`, `en-US` — default)
  - **Kokoro Heart**, **Kokoro Bella**, **Kokoro Michael Natural** (`0.65 am_michael + 0.35 am_fenrir`), **Kokoro Michael**, **Kokoro Nicole**, **Kokoro Emma (UK)**, **Kokoro George (UK)**
  - **Kokoro Custom** (`com.vicnaum.kokorovoice.custom`) — live 2-speaker voice blender across **all 28 speakers** in `voices.npz`, with live blend ratio (`0–100%`), base pace (`0.75–1.35×`), and accent (`en-US` / `en-GB`)
- **True Live Sandboxed IPC** (`~/Library/Application Support/KokoroVoice/config.json`):
  - Uses POSIX `getpwuid(getuid())` + atomic JSON writes + `mtime`-checked reload on every utterance so changes made in the Main Window or Menu Bar Extra take effect immediately inside `KokoroVoiceExtension.appex` with zero restarts.
- **3 Native Apple Silicon Efficiency & Latency Profiles**:
  - **Ultra-Low (`ultra-low`)**: `48`-char opening clause, `160`-char max chunk, `10 ms` lead, `150 ms` sentence pause, `64 MB` `MLX.GPU` cache cap + post-utterance cache reclaim (ideal for VoiceOver & low-RAM Macs)
  - **Balanced (`balanced`, default)**: `90`-char opening clause, `280`-char max chunk, `20 ms` lead, `240 ms` sentence pause, `420 ms` paragraph pause, `256 MB` `MLX.GPU` cache cap
  - **Studio (`studio`)**: `180`-char opening clause, `420`-char max chunk, `35 ms` lead, `300 ms` sentence pause, `520 ms` paragraph pause, `512 MB` `MLX.GPU` cache cap (books & long-form narration)
- **Native macOS Menu Bar Extra**: 1-click Latency Profile switching, active voice / custom blend picker, **Speak Clipboard**, last TTFA/RTF readout, and quick link to Spoken Content settings.
- **100% Offline Privacy**: Strictly sandboxed (`com.apple.security.app-sandbox: true`) with **no** `com.apple.security.network.client` entitlement.

## Requirements

- Apple Silicon Mac (`arm64`)
- macOS 15.0+
- Xcode 16+ / 26+ / 27+ (with `MetalToolchain` — `install.sh` auto-downloads it if missing)

## One-Click Install

```bash
chmod +x install.sh uninstall.sh build-dmg.sh download_models.sh
./install.sh
```

To also install a Login LaunchAgent so the Menu Bar Extra & AudioUnit stay warm after login:

```bash
./install.sh --with-prewarm
```

## Build a Drag-to-Applications `.dmg`

```bash
./build-dmg.sh
# Outputs: .build/KokoroVoice-macOS.dmg (gitignored)
```

## Uninstall

```bash
./uninstall.sh
```

## Architecture

- `Shared/KokoroConfig.swift` — Codable `config.json` IPC model (`LatencyProfile`, `CustomVoiceConfig`, all 28 `KokoroSpeaker` entries, `KokoroConfigStore` with POSIX real-home resolution & `mtime` caching).
- `Extension/KokoroAudioUnit.swift` — Lock-free real-time `AVSpeechSynthesisProviderAudioUnit`, background FP32 warm-up, dynamic `MLX.GPU.set(cacheLimit:)`, dual-budget chunker, raised-cosine seam fades, `tanh` soft-clipper, and `OSLog` telemetry.
- `Extension/VoiceManifest.swift` — 9 registered system voices including live-tunable `Kokoro Custom`.
- `Extension/SSML.swift` — SSML & prosody rate parser + natural symbol/URL/paragraph text normalizer.
- `App/KokoroVoiceApp.swift`, `App/KokoroAppState.swift`, `App/ContentView.swift` — Native SwiftUI Main Window + `MenuBarExtra`.

## License

MIT (see [LICENSE](LICENSE)). Kokoro-82M weights are Apache-2.0.
