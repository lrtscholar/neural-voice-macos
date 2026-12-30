# KokoroVoice v2.2 — Native Mac Edition (`neural-voice-macos`)

**100% native, 100% offline Apple Silicon neural System Voice for macOS.**

Zero Python, zero local HTTP servers, zero network entitlements, zero cross-platform compromises. Built exclusively in Swift with **MLX / Metal** inside a genuine macOS `AVSpeechSynthesisProviderAudioUnit` (`ausp/kkro/Vicn`) so **Spoken Content, VoiceOver, `say`, and every `AVSpeechSynthesizer` app** speak with ultra-low-latency, studio-grade neural voices.

## Highlights

- **9 Registered macOS System Voices**:
  - **Kokoro Heart Natural** (`0.72 af_heart + 0.28 af_bella`, `en-US` — default)
  - **Kokoro Heart**, **Kokoro Bella**, **Kokoro Michael Natural** (`0.65 am_michael + 0.35 am_fenrir`), **Kokoro Michael**, **Kokoro Nicole**, **Kokoro Emma (UK)**, **Kokoro George (UK)**
  - **Kokoro Custom** (`com.vicnaum.kokorovoice.custom`) — live 2-speaker voice blender across **all 28 speakers** in `voices.npz`, with live blend ratio (`0–100%`), base pace (`0.75–1.35×`), and accent (`en-US` / `en-GB`)
- **Custom Low-Latency Apple Silicon `KokoroSwift` Engine (`Packages/KokoroSwift/`)**:
  - Eliminates **~300–650 per-phoneme / per-frame GPU→CPU `.item()` sync barriers per chunk** via a single bulk duration readback + O(C × T) `MLX.take` gather alignment (replacing dense one-hot alignment matrices and matmuls) and zero-sync CPU timestamp prediction.
  - Pre-fuses all **~85 `ConvWeighted` layers** (L2 weight-norm, transpose, and bias reshape) once at init, pre-transposes all **5 BiLSTMs** with fused biases and O(N) backward pass, caches FP32 STFT/iSTFT Hanning windows, and caches both US & UK Misaki G2P dictionaries.
  - Zero-copy in-place Audio DSP (`KokoroAudioUnit.swift`): scans silence bounds, applies cached raised-cosine seam fades and fast `tanhf` soft-clipping directly into the lock-free playback buffer.
  - Prosody-safe opening split: splits long comma-less sentences at natural conjunction/breath word boundaries before falling back to spaces.
- **True Live Sandboxed IPC** (`~/Library/Application Support/KokoroVoice/config.json`):
  - Uses POSIX `getpwuid(getuid())` + atomic JSON writes + `mtime`-checked reload on every utterance so changes made in the Main Window or Menu Bar Extra take effect immediately inside `KokoroVoiceExtension.appex` with zero restarts.
- **3 Native Apple Silicon Efficiency & Latency Profiles** + **Per-Voice Presets & Advanced Settings (v2.2)**:
  - **Ultra-Low (`ultra-low`)**: `48`-char opening clause, `160`-char max chunk, `10 ms` lead, `150 ms` sentence pause, `64 MB` `MLX.GPU` cache cap (ideal for VoiceOver & low-RAM Macs)
  - **Balanced (`balanced`, default)**: `90`-char opening clause, `280`-char max chunk, `20 ms` lead, `240 ms` sentence pause, `420 ms` paragraph pause, `256 MB` `MLX.GPU` cache cap
  - **Studio (`studio`)**: `180`-char opening clause, `420`-char max chunk, `35 ms` lead, `300 ms` sentence pause, `520 ms` paragraph pause, `512 MB` `MLX.GPU` cache cap (books & long-form narration)
  - **Independent Per-Voice Tuning**: 5 curated presets per voice (*Instant VoiceOver*, *Natural Daily*, *Studio Narration*, *Technical Docs*, *Audiobook Warm*) plus per-voice sliders for speed, chunk budgets, sentence pause, seam fade, and Metal cache limit.
- **Speech Accuracy & Live Pronunciation Dictionary (v2.2)**: Toggle expansion of technical units (`24 kHz`, `48 GB`, `896 GB/s`, `90 ms`), currency (`$19.99`, `$1.2B`), version numbers (`v2.2.0`), tech acronyms (`macOS`, `VRAM`, `CUDA`, `MLX`, `ONNX`), optional `snake_case`/`camelCase` splitting, URL simplification, and custom whole-word `term → spoken` overrides — with live spoken-text preview inside the app and instant reload via `config.json`.
- **Native macOS Menu Bar Extra**: 1-click Latency Profile switching, active voice / custom blend picker, **Speak Clipboard**, last TTFA/RTF readout, and quick link to Spoken Content settings.
- **100% Offline Privacy**: Strictly sandboxed (`com.apple.security.app-sandbox: true`) with **no** `com.apple.security.network.client` entitlement.

## Measured M5 Max Performance (v2.0.0 → v2.1.0)

Live end-to-end `AVSpeechSynthesizer.write` warm benchmarks on Apple M5 Max (`Kokoro Heart Natural`, `24,000 Hz`, exact FP32 quality, zero `retryFallbackVoice`):

| Workload | Profile | v2.0.0 TTFA | v2.1.0 TTFA | Speedup | v2.1.0 RTF |
| --- | --- | ---: | ---: | ---: | ---: |
| Short UI alert (~4 words) | Balanced | 77.7 ms | **42.2 ms** | **1.84×** | 0.043 (23× RT) |
| Medium sentence (~18 words) | Ultra-Low | — | **119.1 ms** | — | 0.045 (22× RT) |
| Medium sentence (~18 words) | Balanced | 212.6 ms | **143.0 ms** | **1.49×** | **0.030 (33× RT)** |
| Long comma-less (~30 words) | Balanced | 418.0 ms | **88.9 ms** | **4.70×** | 0.033 (30× RT) |
| Long comma-less (~30 words) | Ultra-Low | — | **103.2 ms** | — | **0.027 (37× RT)** |
| Multi-paragraph (~25 s audio) | Ultra-Low | 165.1 ms | **94.0 ms** | **1.76×** | 0.032 (32× RT) |
| Multi-paragraph (~25 s audio) | Balanced | 190.7 ms | **147.6 ms** | **1.29×** | 0.036 (28× RT) |
| Multi-paragraph (~25 s audio) | Studio | 405.7 ms | **205.1 ms** | **1.98×** | **0.027 (37× RT)** |

## Apple M5 Max Fleet & Topology Note (December 2026)

- **Why Kokoro-82M (Apache-2.0) Native MLX Wins for macOS System Voice**: Unlike multi-billion-parameter Audio-LLMs that incur heavy prefill latency and multi-GB KV caches, Kokoro-82M is an 82M non-LLM architecture with permissive **Apache-2.0** weights and a ~420 MB footprint. Running natively on Metal/MLX inside a strictly offline sandboxed `AVSpeechSynthesisProviderAudioUnit`, it sustains **42–94 ms warm TTFA** (23–37× real-time) — ideal for VoiceOver, Spoken Content, and instant UI interrupts without competing with foreground workloads.
- **M5 Max Unified Memory Guidance (36 / 48 / 64 / 128 GB — plan around ~70–75% usable app RAM)**:
  - **36 GB** (32-core GPU, 460 GB/s) & **48 GB** (40-core GPU, 614 GB/s): Effortless daily `KokoroVoice` plus single-model studio hosting of `Qwen3-TTS-1.7B` (~14 GB BF16, Apache-2.0) or `Ming-3.0-tts-tiny` (~19.5 GB BF16, MIT).
  - **64 GB** (40-core GPU, 614 GB/s): Comfortable headroom for concurrent `KokoroVoice` + frontier TTS/ASR hosting (`Qwen3-TTS-1.7B`, `Ming-3.0-tts-tiny`, `Cohere Transcribe 2.0`, 4-bit `VibeVoice-ASR`); 4-bit `ZONOS3-Small` (~45–49 GB) is tight.
  - **128 GB** (40-core GPU, 614 GB/s): The only single-node personal machine able to comfortably host 4-bit **`ZONOS3-Small`** (~45–49 GB, Apache-2.0; full BF16 ~152 GB still exceeds 128 GB) and BF16 24B–31B Audio/Omni-LLMs locally.
- **Pairing for Pattern A (LAN Hub + Mobile Thin Clients)**: Keep `KokoroVoice.app` strictly offline with zero network entitlements for local macOS speech, and run a separate [`mlx-audio`](https://github.com/Blaizzy/mlx-audio) OpenAI-compatible server (or Swift integration via canonical [`Neywa-Labs/mlx-audio-swift`](https://github.com/Neywa-Labs/mlx-audio-swift) / the companion [`neural-system-voice`](https://github.com/lrtscholar/neural-system-voice) hub) on the M5 Max to serve frontier Audio-LLMs (`Qwen3-TTS-1.7B`, `Ming-3.0-tts-tiny`, 4-bit `ZONOS3-Small`) over private LAN. Mobile thin clients (iPad Pro M5, Galaxy S25 Ultra, and Jetsam-constrained 4 GB iPhone 12) can offload studio synthesis to the M5 Max on Wi-Fi while using lightweight Apache-2.0 on-device fallbacks like **`Gradium Phonon 31M`** (~85–140 MB peak RAM) or `Kokoro-82M INT8` when away from the LAN.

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

## Research & LLM Engineering Handoff

- [docs/APPLE_SILICON_PROFILING_AND_HANDOFF.md](docs/APPLE_SILICON_PROFILING_AND_HANDOFF.md) — M5 Max profiling breakdown, P0–P2 `KokoroSwift` optimizations, verified macOS 15–27 AudioUnit gotchas, and next-step opportunities for future LLMs.
- [docs/OPEN_SOURCE_TTS_STT_DECISION_GUIDE_DEC_2026.md](docs/OPEN_SOURCE_TTS_STT_DECISION_GUIDE_DEC_2026.md) — Complete December 2026 Open-Source TTS & STT Model Decision Guide (license gates, 5-device memory/Jetsam constraints, and fleet topologies).

## Architecture

- `Packages/KokoroSwift/` — Local optimized KokoroSwift package (MIT, attributed to `mlalma/kokoro-ios` & `vicnaum/kokoro-ios`).
- `Shared/KokoroConfig.swift` — Codable `config.json` IPC model (`LatencyProfile`, `VoiceTuningSettings`, `AccuracySettings`, `CustomVoiceConfig`, all 28 `KokoroSpeaker` entries, `KokoroConfigStore` with POSIX real-home resolution & `mtime` caching).
- `Extension/KokoroAudioUnit.swift` — Lock-free real-time `AVSpeechSynthesisProviderAudioUnit`, background FP32 warm-up, dynamic `MLX.GPU.set(cacheLimit:)`, prosody-safe dual-budget chunker, zero-copy in-place DSP, and `OSLog` telemetry.
- `Extension/VoiceManifest.swift` — 9 registered system voices including live-tunable `Kokoro Custom`.
- `Extension/SSML.swift` — SSML & prosody rate parser + configurable accuracy normalization (units, currency, versions, acronyms, code identifiers, custom pronunciation dictionary).
- `App/KokoroVoiceApp.swift`, `App/KokoroAppState.swift`, `App/ContentView.swift` — Native SwiftUI Main Window + `MenuBarExtra`.

## License

MIT (see [LICENSE](LICENSE)). Kokoro-82M weights are Apache-2.0. Vendored `Packages/KokoroSwift/` retains its original MIT license and attribution to `mlalma/kokoro-ios` and `vicnaum/kokoro-ios`.
