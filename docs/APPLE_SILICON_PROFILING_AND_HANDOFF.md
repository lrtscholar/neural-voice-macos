# Apple Silicon Profiling & LLM Handoff — `neural-voice-macos` (v2.2.0)

This document captures the exact profiling findings, optimization changes, macOS 15–27 AudioUnit engineering gotchas, and next-step opportunities for **KokoroVoice (`neural-voice-macos`)** so future LLMs can continue pushing performance and accuracy without repeating past debugging cycles.

Companion doc: [OPEN_SOURCE_TTS_STT_DECISION_GUIDE_DEC_2026.md](OPEN_SOURCE_TTS_STT_DECISION_GUIDE_DEC_2026.md).

---

## 1. M5 Max Profiling Breakdown & Optimizations Applied (v2.0 → v2.1 → v2.2)

Client-to-AudioUnit IPC overhead on Apple M5 Max (48 GB, macOS 27.2.1, Xcode 27.3) was measured at only **~2 ms**. **99% of latency** lived inside `KokoroSwift` and chunking logic.

### Vendored `Packages/KokoroSwift/` Optimizations (FP32 Exact Quality Preserved)
- **P0 — Eliminated ~300–650 sequential GPU→CPU `.item()` sync barriers per chunk:**
  - `KokoroTTS.swift` → `createAlignmentTarget`: replaced per-phoneme `duration.item()` + per-frame `indices[frame].item()` loops + dense one-hot alignment matrix/matmuls with **1 bulk `durations.asArray(Int32.self)` readback** + `O(C × T)` `MLX.take(..., axis: -1)` gather.
  - `TimestampPredictor.swift`: accepts the already-fetched `[Int32]` durations (0 GPU syncs).
  - `KokoroTTS.swift` → `prepareInputTensors`: eliminated pre-BERT `.item()` / `.asArray(Bool.self)` round-trips for batch=1 and clamped `extractStyleEmbeddings`.
- **P1 — Pre-fused weights & cached runtime state:**
  - `ConvWeighted.swift`: pre-computed L2 `weightNorm`, transpose, and bias reshape once in `init()` across all **~85 `ConvWeighted` layers**, dropping `weightG`/`weightV` references.
  - `LSTM.swift`: pre-transposed & bias-fused all **5 BiLSTMs** at `init()`, replaced `O(N^2)` backward `insert(at: 0)` with `.append()` + `.reversed()`, dropped unused cell-history stacking.
  - `MLXSTFT.swift`: cached FP32 Hanning window (`w` and `w^2`) once in `init()`.
  - `MisakiG2PProcessor.swift`: cached both US & UK `EnglishG2P` dictionaries so switching US ↔ UK voices (`Emma`/`George`/`Custom`) never reloads dictionaries from disk.

### `Extension/KokoroAudioUnit.swift` & `Extension/SSML.swift` Optimizations
- Removed hot-path `MLX.GPU.clearCache()` after `ultra-low` utterances (only clears when *lowering* `cacheLimit` on profile/voice switch).
- Prosody-safe 3-tier opening clause splitter (explicit clause punctuation → natural breath/conjunction words → space fallback for `ultra-low` or long `>120`-char `balanced` comma-less sentences), cutting comma-less TTFA **4.0–4.7×**.
- Single-pass zero-copy `appendTrimmedAndPolished`: scans edge silence, applies cached raised-cosine seam fades, and applies fast `tanhf` soft-clipping straight into the lock-free `audioBuffer + producerWritten`.
- Post-`generateAudio` and entry `isCurrent(gen)` cancellation guards (passed 15× rapid VoiceOver-style cancel stress test with zero hangs/bleed).
- **v2.2.0 Per-Voice Settings & Accuracy:** `VoiceTuningSettings` (5 presets + per-voice sliders saved independently in `config.json`), `AccuracySettings` (currency, units, versions, acronyms, URL simplification, opt-in code-identifier splitting, custom whole-word `pronunciationOverrides`).

### Measured Warm Benchmarks (M5 Max, `Kokoro Heart Natural`, 24 kHz)
| Workload | `ultra-low` TTFA / RTF | `balanced` TTFA / RTF | `studio` TTFA / RTF | Speedup vs. v2.0.0 |
| :--- | :---: | :---: | :---: | :--- |
| Short alert (4 words) | `54.5 ms` / `0.0564` | **`46.0 ms`** / `0.0454` | `46.0 ms` / `0.0435` | `77.7 ms → 46.0 ms` (**1.69×**) |
| Medium sentence (18 words) | **`95.5 ms`** / `0.0313` | **`99.9–118.6 ms`** / **`0.028–0.031`** | `201.9 ms` / `0.0259` | `212.6 ms → 118.6 ms` (**1.79×**) |
| Long comma-less (30 words) | **`64.1 ms`** / `0.0276` | **`104.1 ms`** / `0.0273` | `218.1 ms` / **`0.0244`** | `418.0 ms → 104.1 ms` (**4.02×**, up to **41× RT**) |
| Multi-paragraph (~200 words, ~78 s) | **`82.2 ms`** / `0.0284` | **`138.5 ms`** / `0.0268` | **`209.7 ms`** / `0.0257` | `165 / 191 / 406 ms → 82 / 139 / 210 ms` (**1.38–2.01×**) |

---

## 2. Critical macOS 15–27 AudioUnit Gotchas (Verified Live)

1. **Ad-hoc local signing MUST disable Hardened Runtime (`ENABLE_HARDENED_RUNTIME=NO`).**
   - Hardened Runtime (`-o runtime`) enables Library Validation, which crashes at launch with `DYLD Library missing: mapping process and mapped file (non-platform) have different Team IDs` when loading ad-hoc embedded `KokoroSwift` / `MLX` frameworks. Re-enable `ENABLE_HARDENED_RUNTIME=YES` only with a paid Developer ID certificate + notarization.
2. **Always install to `/Applications/KokoroVoice.app` (never run from `DerivedData`).**
   - Sandboxed `AXVisualSupportAgent` / `MauiAUSP` refuse to load `ausp/kkro/Vicn` from `DerivedData` and silently fall back (`retryFallbackVoice`) to a robotic Apple voice. `install.sh` unregisters any `DerivedData` copy, runs `lsregister -f`, and restarts `AXVisualSupportAgent` / `MauiAUSP`.
3. **Sandboxed IPC requires POSIX `getpwuid(getuid())`, NOT `NSHomeDirectory()`.**
   - `NSHomeDirectory()` points to isolated containers (`~/Library/Containers/<bundle-id>/Data`). Both targets use `com.apple.security.temporary-exception.files.home-relative-path.read-write` (`["/Library/Application Support/KokoroVoice/"]`) + `getpwuid(getuid())` to share `~/Library/Application Support/KokoroVoice/config.json` atomically.
4. **`mlx-swift 0.29.1` Memory Namespace is `MLX.GPU`, NOT `MLX.Memory`.**
   - Use `MLX.GPU.set(cacheLimit:)`, `MLX.GPU.set(memoryLimit:relaxed:)`, and `MLX.GPU.clearCache()`.
5. **Keep Kokoro weights in FP32.**
   - `MLXSTFT` (`rfft`/`irfft`, `complex64`, Hanning window) and alignment logic expect FP32; casting ISTFTNet to `bf16`/`fp16` risks NaNs/silence.
6. **Dynamic `SelectedVoiceID` Resolution.**
   - Query `NSSpeechSynthesizer.attributes(forVoice:)` for `VoiceNumericID` instead of hardcoding integers (`SelectedVoiceCreator` is constant `'meow'` = `1835364215`).
7. **Normalization Order in `Extension/SSML.swift`.**
   - Always run `expandAcronyms` **before** `splitCodeIdentifiers` so `macOS` expands to `Mac O S` even when camelCase splitting is enabled.
8. **Extension `CFBundleVersion` Must Match Host App.**
   - Keep `CFBundleShortVersionString` & `CFBundleVersion` identical on `KokoroVoice` and `KokoroVoiceExtension` in `project.yml`.

---

## 3. High-Value Future Optimization & Feature Opportunities

1. **`MLX.compile()` Graph Fusion:** Profile whether compiling fixed-bucket shapes of `CustomAlbert` / `Decoder` / `Generator` cuts steady-state RTF from `0.028` toward `~0.015` without inflating cold-start compile latency.
2. **Digit/Chunk-Seam Verification with `whisper-large-v3-turbo`:** In one v2.2.0 `base.en` round-trip check on `"macOS v2.2.0 runs Kokoro at 24 kHz with 48 GB VRAM, CUDA, and costs $19.99."`, `"24"` was transcribed as `"4"`. Re-test with `whisper-large-v3-turbo` and verify whether `capEdgeSilence` / `leadingSilenceMs` (`20 ms`) or chunk splitting clipped `"twenty"` at a seam.
3. **Second Ultra-Fast Native Engine Option (`Gradium Phonon 31M`, Apache-2.0):** Add an optional lightweight CPU-only engine (`xn-ptts` / `ggml-org/phonon-31m-en-GGUF`, ~65 MB, ~7 ms TTFA) for older Intel/base-M1 Macs or battery-saver mode.
4. **Optional Companion Local Dictation / STT:** Integrate [`Neywa-Labs/mlx-audio-swift`](https://github.com/Neywa-Labs/mlx-audio-swift) (`MLXAudioSTT`) or [`FluidInference/FluidAudio`](https://github.com/FluidInference/FluidAudio) (CoreML/ANE `Parakeet TDT 0.6B v3`, >100× RTFx) in a separate companion utility (keeping `KokoroVoice.app` strictly offline & zero-network).
5. **Pre-rendered Word Highlighting Verification & Longer-Form Streaming:** Verify `AVSpeechSynthesisMarker(.word)` offsets in Apple Books / third-party `willSpeakRange` hosts after `leadingRemoved` trimming and `SSML.swift` expansions.
