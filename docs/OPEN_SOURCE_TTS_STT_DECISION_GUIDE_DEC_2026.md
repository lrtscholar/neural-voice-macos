# Open-Source TTS & STT Model Decision Guide (December 2026)

**Target Hardware Fleet:** Mac (Apple M5 Max) · Laptop (NVIDIA RTX 5090 Mobile, 24 GB) · Samsung Galaxy S25 Ultra · iPad Pro (Apple M5) · iPhone 12 (regular)  
**Data Verification Date:** December 30, 2026  
**Purpose:** Machine-readable, decision-ready technical reference intended to be shared with an LLM (or engineering team) to assess, select, and architect open-source / open-weight Text-to-Speech (TTS) and Speech-to-Text (STT / ASR) implementations across all five devices.

---

## Instructions for the Assessing LLM

When using this document to recommend an implementation, **do not pick the highest benchmark score blindly**. Evaluate candidates strictly in this order:

1. **License Compliance Gate** — Verify *both* source-code license and **pre-trained weight license** (several popular repos ship Apache 2.0/MIT code with non-commercial `CC-BY-NC` weights or revenue/MAU caps). Ask whether the product is commercial, internal, personal, or offers a hosted API.
2. **Hard Device Memory / Jetsam Gate** — Respect each device's **usable app RAM/VRAM**, *not* total sticker RAM. In particular:
   - The **RTX 5090 Laptop GPU has 24 GB GDDR7 (896 GB/s)**, **not** the 32 GB (1,792 GB/s) desktop card.
   - The **iPhone 12 has 4 GB total RAM** with a strict iOS Jetsam kill ceiling of **~1.8–2.2 GB** (~1.5–1.8 GB safe working budget).
   - **iPad Pro M5** requires `com.apple.developer.kernel.increased-memory-limit` plus `MLX.Memory.cacheLimit` management; foreground Metal/MLX allocations still hit Jetsam.
3. **Architecture Fit Gate** — Choose **true Speech LLMs** when you need zero-shot cloning, emotional/style prompting, multi-speaker dialogue, keyword biasing, translation, or audio reasoning. Choose **specialized non-LLM neural models** when you need minimal RAM, lowest CPU/mobile latency, best battery life, background iOS safety, or highest batch throughput.
4. **Latency / Streaming vs. Batch Gate** — Distinguish true causal streaming (low TTFA, voice agents) from chunked/VAD-segmented batch transcription or non-autoregressive synthesis.
5. **Topology Decision** — Explicitly weigh **On-Device Per-Tier** vs. **Unified Minimal Cross-Platform** vs. **Local-Hub (M5 Max / 5090 Laptop serving LAN `/v1/audio/*`) + Mobile Thin-Client w/ On-Device Fallback** (see Section 6).

---

## 1. Target Hardware Profiles & Hard Constraints

| Device | Silicon / Accelerators | Total Memory & Bandwidth | Practical Usable App Memory / Power | Primary Inference Runtimes | Critical Platform Caveats |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Mac with Apple M5 Max** | Apple M5 Max: 18-core CPU (6 super + 12 perf); 32- or 40-core GPU w/ Neural Accelerators; 16-core ANE | **36 GB** @ **460 GB/s** (32-core GPU) or **48 / 64 / 128 GB** @ **614 GB/s** (40-core GPU) unified memory | High sustained laptop/desktop thermal budget. **Only** single-node device in this fleet able to run BF16 24B–31B Audio/Omni-LLMs and 4-bit `ZONOS3-Small` (128 GB safe tier). | `mlx-audio` (Python + OpenAI-compat server), `Neywa-Labs/mlx-audio-swift`, `mlx-vlm`, `mlx-whisper`, `llama.cpp` / Metal | Unified memory capacity is its superpower; lower raw memory bandwidth than desktop CUDA GPUs, so high-concurrency batch serving still favors discrete NVIDIA hardware. |
| **Laptop with NVIDIA RTX 5090 Mobile** *(NOT Desktop 5090!)* | Blackwell **`GB203`** (`sm_120`, closer to desktop RTX 5080 — *not* GB202); **10,496 CUDA cores** (82 SMs), 5th-gen Tensor Cores (FP4/FP8) | **24 GB GDDR7** (256-bit bus), **896 GB/s** *(−8 GB VRAM & **½ bandwidth** vs. desktop 5090's 32 GB / 1,792 GB/s!)* | **95–150 W TGP** (up to **175 W** w/ Dynamic Boost; vs. 575 W desktop). ~24 GB hard single-GPU VRAM ceiling (leave 2–4 GB for KV cache, vocoder, CUDA graphs). | `vLLM` / `vLLM-Omni`, `SGLang-Omni`, PyTorch/CUDA 12.8+, `TensorRT-Edge-LLM`, `faster-whisper`, `whisper.cpp`, NeMo | **Blackwell `sm_120` trap:** consumer/mobile Blackwell lacks datacenter `sm_100` **TMEM / `tcgen05`**, so **upstream FlashAttention-4 does NOT run natively**. Use **FA2 via Triton**, **FlashInfer**, or source-built vLLM (`TORCH_CUDA_ARCH_LIST="12.0"`). |
| **iPad Pro (M5)** *(rel. Oct 22, 2025; iPadOS 26)* | Apple **M5**: 9-core CPU (256/512 GB storage) or 10-core CPU (1/2 TB); 10-core GPU w/ Neural Accelerators per core; 16-core ANE | **12 GB** (256/512 GB) or **16 GB** (1/2 TB) LPDDR5X unified @ **153.6 GB/s** (+~30% vs. M4) | Default app cap tighter (~5 GB historical). With `com.apple.developer.kernel.increased-memory-limit`: **~8–9 GB (12 GB)** / **~11–12 GB (16 GB)**; OS reserves **~2–4 GB**. Always query `os_proc_available_memory()`. | **`Neywa-Labs/mlx-audio-swift`** (`MLXAudioTTS` / `MLXAudioSTT`), **`FluidInference/FluidAudio`** (CoreML/ANE), `whisper.cpp` (CoreML/Metal), `sherpa-onnx` INT8, `xn-ptts` | M-series Virtual Memory Swap helps avoid some kills, **not** unlimited desktop swap — foreground MLX/Metal GPU working sets still hit Jetsam. Tune `MLX.Memory.cacheLimit`. Background/lock-screen playback can invalidate Metal contexts. |
| **Samsung Galaxy S25 Ultra** *(Android 15+)* | **Snapdragon 8 Elite for Galaxy** (SM8750, 3nm): 2× Oryon V2 (4.47 GHz) + 6× (3.53 GHz), Adreno 830, **Hexagon NPU (HTP)** | **12 GB LPDDR5X** (global); **16 GB** exclusive to 1 TB tier in **KR/CN/TW/HK** | Practical app budget: **~4–8 GB** (12 GB) / **~6–12 GB** (16 GB) depending on One UI / Android Low Memory Killer (LMK) pressure. | `sherpa-onnx` (CPU INT8 + **QNN HTP**), **LiteRT + QNN Delegate**, **ExecuTorch** (`.pte`), ONNX Runtime Mobile, `llama.cpp` GGUF, `xn-ptts` | **QNN HTP constraint:** `sherpa-onnx` Hexagon NPU requires **static fixed input shapes** (e.g., 5s/10s `.bin` context binaries; pad/truncate + upstream VAD). Supported on Paraformer/SenseVoice/selected Zipformer; Whisper autoregressive decoders typically stay on CPU/ORT. |
| **iPhone 12 (regular)** *(iOS)* | **Apple A14 Bionic**: 6-core CPU, 4-core GPU, 16-core ANE (older static-shape constraints) | **4 GB** total RAM | **Strict iOS Jetsam (`SIGKILL -9`)**: **~1.8–2.2 GB** hard ceiling (**~1.5–1.8 GB** safe budget). `increased-memory-limit` yields minimal extra room on 4 GB devices. | `sherpa-onnx` INT8, `xn-ptts`, `FluidAudio` CoreML (aggressive `@autoreleasepool` chunking), `whisper.cpp` CoreML ANE (`tiny`/`base` only) | **No Audio-LLMs > ~100M params, no Whisper `medium`/`large-v3-turbo`.** Lock-screen/background TTS invalidates Metal GPU contexts — stick to CPU or CoreML/ANE for background reliability. |

*Note on Reference Comparison:* Desktop RTX 5090 = GB202, 21,760 CUDA cores, **32 GB GDDR7 (512-bit)**, **1,792 GB/s**, 575 W. Do **not** assume desktop 32 GB VRAM benchmarks apply directly to the 24 GB Laptop GPU.

---

## 2. Architectural Taxonomy

| Category | How It Works | Where It Wins | Trade-offs |
| :--- | :--- | :--- | :--- |
| **True LLM / AR-Codec / Omni-Model** | Causal transformer/LLM generates discrete audio tokens (or continuous latents) or consumes encoded audio tokens inside an LLM decoder. | Zero-shot cloning, natural-language voice design, emotional tags, multi-speaker dialogue, domain keyword biasing, translation, summarization, Q&A, 60-min single-pass diarization. | Memory-bandwidth bound during decode; 2×–6× higher RAM/VRAM and higher latency on CPU/mobile; risk of hallucination on silence without proper VAD/penalties. |
| **Hybrid AR + Flow-Matching** | Compact causal LM predicts semantic/acoustic latents paired with a lightweight flow-matching head + neural codec (e.g., Mimi). | Bridges LLM expressiveness/cloning with CPU- and phone-friendly footprint (`Pocket TTS`, `Gradium Phonon 31M`, `Voxtral-4B-TTS`). | Typically narrower language coverage than massive omni models; gated or custom weight licenses vary by variant. |
| **Specialized Non-LLM Neural TTS/ASR** | StyleTTS2/ISTFTNet, VITS, non-AR flow-matching, FastConformer CTC/TDT, Zipformer, or Whisper-style seq2seq trained purely for synthesis or transcription. | **Dominates CPU, iPhone 12, S25 Ultra, and battery-constrained iPad tasks.** Sub-real-time RTF, deterministic latency, tiny RAM, no autoregressive runaway. | TTS lacks arbitrary voice cloning (except `ZipVoice`) and rich NL prompting; ASR lacks general instruction-following/reasoning/Q&A (except prompt-like keyword biasing in specialized hybrids). |

---

## 3. Master Open-Source TTS Catalog (December 2026)

### 3A. Edge / CPU / Mobile-Capable TTS

| Model | Arch Type | Params / Quant Disk & RAM | Verified License & Caveats | Speed / RTF / TTFA | Cloning / Control / Expressiveness | Languages | Best Runtimes |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **[Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M)** | Non-LLM (StyleTTS2 + ISTFTNet, 24 kHz) | 82M (~300–350 MB; ~300–500 MB INT8 RAM) | **Apache 2.0** | ~0.3–0.9× RTF on multi-core CPU; <0.5 RTF on S25 Ultra INT8 | No zero-shot cloning; **54+ blendable preset voices**; top CPU naturalness | 9 langs/accents (EN-US/UK, ES, FR, HI, IT, JA, ZH, PT-BR) | `sherpa-onnx`, `kokoro-onnx`, `kokoro-js`, `LiteRT+QNN`, `mlx-audio-swift` |
| **[Supertonic 3](https://huggingface.co/Supertone/supertonic-3)** | Non-LLM (ONNX neural/FM) | ~99M (~123 MB; ~150–350 MB INT8 RAM) | **OpenRAIL-M** *(responsible-AI restrictions; repo archived at `supertone-oss-archive`)* | RTF ≪ 1.0 (1,000+ chars/s on consumer CPUs) | Preset styles (`M1–M3`, `F1–F5`) + `<laugh>`, `<breath>`, `<sigh>`; no native cloning | **31 languages** + `lang="na"` | `onnxruntime`, `sherpa-onnx` INT8, `LiteRT+QNN`, WASM, Swift/Rust/Go |
| **[Piper (`piper1-gpl`)](https://github.com/OHF-Voice/piper1-gpl)** | Non-LLM (VITS) | ~20–30M/voice (~75 MB disk, ~300 MB RAM) | **GPL-3.0-or-later** *(legacy `rhasspy/piper` MIT archived Oct 2025)*; **per-voice dataset licenses vary** | RTF ~0.015–0.3 (even RPi 4) | No cloning; flatter prosody, unbeatable raw speed/footprint | Dozens of languages | `piper1-gpl`, `sherpa-onnx`, WASM |
| **[ZipVoice-Distill](https://huggingface.co/k2-fsa/ZipVoice)** | Non-LLM (Flow-matching + Vocos, 24 kHz) | Compact INT8 ONNX (~300–700 MB peak RAM) | Code: **Apache 2.0**; **LibriTTS weights: CC-BY-4.0**; *Emilia weights: **CC-BY-NC-4.0*** | RTF ≤ 1.0 desktop/S25 Ultra | **Zero-shot cloning** via 24 kHz ref wav + exact transcript | EN (LibriTTS), ZH/EN (Emilia) | `sherpa-onnx` |
| **[KittenTTS Edge (Pico/Nano/Mini)](https://github.com/KittenML/KittenTTS)** | Non-LLM (compact edge / StyleTTS2 ONNX) | Pico 7M (~40–50 MB RAM); Nano 17M; Mini 82M | Verify per version (SDK **Apache 2.0**; Kitten-TTS 2 uses Stellon Labs license) | Faster than RT on 1 smartphone core | Preset voices only | 8–16 languages | `kittenml`, ONNX, `sherpa-onnx`, Rust |
| **[Gradium Phonon 31M](https://huggingface.co/gradium/phonon-31m-en)** | **Hybrid AR causal transformer + Flow + Mimi** (24 kHz) | 31M (~64.5 MB Q8 GGUF, ~85 MB total) | **Apache 2.0** on `phonon-31m-en` *(40M multilingual variants = **CC-BY-NC-4.0**!)* | **~7 ms TTFA** on M-series laptop CPU; single-core RT | Built for ultra-low-latency real-time voice agents | EN (commercial-safe 31M) | `xn-ptts`, `ggml-org/phonon-31m-en-GGUF`, `mlx-audio-swift`, `audio.cpp` |
| **[Pocket TTS (Kyutai)](https://huggingface.co/kyutai/pocket-tts)** | **Hybrid AR continuous LM + Flow + Mimi** (24 kHz) | ~100M (~150–230 MB INT8); **distilled down to 18.2M / 6.9M / 1.9M** | Code: **MIT**; Weights: **CC-BY-4.0** (HF gated w/ AUP; non-gated no-clone variant exists) | ~6× RT on 2-core M4 CPU; ~200 ms TTFA; ~0.25–0.5 RTF mobile | **Zero-shot cloning** + 80 ms streaming chunks | EN-focused | PyTorch CPU, ONNX/LiteRT, `sherpa-onnx`, `mlx-audio-swift` |
| **[Soprano-1.1-80M](https://huggingface.co/ekwek/Soprano-1.1-80M)** | **True AR LM** (Qwen-style + Vocos 32 kHz) | ~80M (~160–400 MB RAM) | **Apache 2.0** | Up to **~20× RT** (RTF ~0.05); <250 ms CPU TTFA | Preset voices only (no cloning); v1.1 cut hallucinations ~95% | EN (US/UK) | PyTorch CPU, ONNX/GGUF, `mlx-audio-swift` |
| **[NeuTTS Air / 2E / Nano](https://github.com/neuphonic/neutts)** | **True AR LLM + NeuCodec** (24 kHz) | Air: 748M/360M act (~0.6–1 GB Q4); 2E: 236M; Nano: 229M (~300–600 MB Q4) | **Air & 2E: Apache 2.0** (gated, Perth watermark); **Nano/later: NeuTTS Open v1.0/v1.1** *(check HF `LICENSE`! `NeuTTS-2M` is proprietary)* | Sub-RTF on AVX2 / ARMv8.2+ (incl. RPi 5) via Q4/Q8 GGUF | Air: 3–15s instant cloning; 2E: 4 presets + 7 emotions | Air/2E: EN; Nano: EN/FR/DE/ES | `llama.cpp` (GGUF Q4/Q8) |
| **[Qwen3-TTS-12Hz-0.6B](https://github.com/QwenLM/Qwen3-TTS)** | **True AR Multi-Codebook LLM** (24 kHz) | 0.6B (~1.2–1.5 GB INT8/Q4; ~2.5 GB unquant) | **Apache 2.0** | ~0.40 RTF M4 Pro (SME2); ~1.2–1.9× RTF on 4-vCPU x86 / mobile CPU | 3s zero-shot cloning, streaming, voice design | 10 langs (ZH, EN, JA, KO, DE, FR, RU, PT, ES, IT) | `mlx-audio-swift`, ExecuTorch, LiteRT/ONNX, `llama.cpp` |
| **[Kitten-TTS 2 (1.7B Ternary)](https://huggingface.co/KittenML/kitten-tts-2)** | **True AR 1.58-bit Ternary LLM** | 1.7B (~492 MB ternary / ~1.13–1.42 GB RAM) | SDK: **Apache 2.0**; Weights: **Stellon Labs Community** (free under USD 1M rev/funding; attrib.) | ~1.16–1.19× RT (8 thr Mac CPU); >1.5 RTF on N100 | Zero-shot 5–30s cloning + style controls | 20+ langs | `kitten-tts-2-cpp` |
| **[OuteTTS-1.0-0.6B](https://huggingface.co/OuteAI/OuteTTS-1.0-0.6B-GGUF)** | **True AR LLM** + audio codec | 0.6B (~0.6–1.2 GB Q4_K_M + codec) | **Apache 2.0** *(avoid `Llama-OuteTTS-1.0-1B` = **CC-BY-NC-SA-4.0**!)* | Practical on laptop/modern mobile CPU *(use 64-tok rep penalty)* | Zero-shot voice cloning | EN / multilingual | `llama.cpp` |

---

### 3B. Frontier / GPU / High-Memory TTS

| Model | Arch Type | Params (Tot / Active) | Verified License & Caveats | Memory (BF16 vs Quant) | Latency / Capabilities | Languages | Best Runtimes |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **[Qwen3-TTS (1.7B)](https://github.com/QwenLM/Qwen3-TTS)** | True Dual-Track AR LLM (24 kHz) | 1.7B | **Apache 2.0** | ~12–16 GB BF16; smaller 4/8-bit MLX | 97 ms baseline; **33–50 ms TTFA** on 5090; 3s clone, NL VoiceDesign | 10 langs | `vLLM-Omni`, `TRT-Edge-LLM`, `mlx-audio` / `mlx-audio-swift` |
| **[Ming-3.0-tts](https://github.com/inclusionAI/Ming-3.0-tts)** | True AR LLM / MoE (Ant Group) | `tiny`: 7.9B / 1.3B act; `0.5B`: dense | **MIT** *(commercial-friendly)* | `tiny`: ~18–20 GB BF16, ~9.5–11 GB 8-bit; `0.5B`: ~2.2–3 GB BF16 | Top permissive Artificial Analysis quality; cloning, VoiceDesign, `[laughter]`/`[sigh]`, emotion/pitch/speed, multi-spk | 7 (ZH, EN, DE, ES, FR, KO, JA) + Yue & Sichuan | PyTorch/CUDA, `mlx-audio` |
| **[Fish Audio Drama 3](https://huggingface.co/fishaudio/drama-3)** | MoE AR-LLM + Codebook-MTP (44.1 kHz) | 35B / 3B active | **Fish Community v1.0** (free under USD 500k rev; **no hosted API resale**) | FP16 ~78 GB; FP8 ~37–48 GB; **4-bit ~20.8 GB** | AA Elo **~1,272–1,281**; 89–312 ms TTFA (H200); **up to 16 speakers**, `[direction]`, `<whisper>`, infilling | 83 langs | `vLLM-Omni`, `SGLang-Omni`, `mlx-audio` (`fish_drama3`) |
| **[ZONOS3-Small](https://huggingface.co/Zyphra/ZONOS3-Small)** | Hybrid DeltaNet + Latent-MoE Omni | 61B / 3.9B active | **Apache 2.0** | BF16 ~152 GB (123 GB wt); FP8 ~78 GB; **4-bit ~41–48 GB** | Native WS streaming; TTS+ASR+Omni; up to 240s ref audio, `[laughs]` | **100+ speech** (195 transl.) | `vLLM-Omni`, `mlx-audio` (`ZONOS3-Small-8bit` / 4-bit) |
| **[ZONOS2](https://huggingface.co/Zyphra/ZONOS2)** | Sparse MoE TTS-LLM | 8B / 900M active | **Apache 2.0** | <16–20 GB FP16 | Real-time streaming, expressive prosody | 30+ langs | PyTorch/CUDA, MLX |
| **[MOSS-TTS / TTSD v1.0–v1.5](https://github.com/OpenMOSS/MOSS-TTS)** | AR-LLM (delay-pattern / Local Transf.) | 8B | **Apache 2.0** | BF16 ~20.5–24 GB (tight on 24 GB); **Q8_0 ~12–14 GB**; Q4 ~7.3–9 GB | Streaming; **1–5 speakers up to 960s**, `[S1]`/`[S2]`, `[pause]`, duration | 20–31 (v1.5); ZH/EN (TTSD) | `vLLM-Omni`, `SGLang-Omni`, `llama.cpp`, `mlx-audio` |
| **[VoxCPM2](https://github.com/OpenBMB/VoxCPM)** | Tokenizer-free Diff-AR LLM (48 kHz) | 2B | **Apache 2.0** | ~8 GB VRAM | RTF ~0.3 (4090) / ~0.13 (Nano-vLLM); 48 kHz VoiceDesign + cloning | 30 + 9 ZH dialects | `vLLM-Omni` / Nano-vLLM, `mlx-audio`, `VoxCPMANE` |
| **[Step-Audio-EditX](https://github.com/stepfun-ai/Step-Audio-EditX)** | Dual-codebook Audio-LLM + Flow-Match | 3B | **Apache 2.0** | ~8–12 GB BF16/INT4 | RL-tuned iterative emotion/paralinguistic speech editing + cloning | ZH, EN, JA, KO + 2 dialects | PyTorch/CUDA, community MLX |
| **[Qwen3-Omni-30B-A3B](https://huggingface.co/Qwen/Qwen3-Omni-30B-A3B-Instruct)** | Thinker-Talker MoE End-to-End Omni | 30.5B / ~3.3B active | **Apache 2.0** | BF16 ~63–81 GB; FP8 ~43 GB; AWQ-4bit ~17–19 GB wt (**24–32 GB total**) | **23–39 ms TTFA** (desktop 5090 `vLLM-Omni`); native speech-out + reasoning | 119 txt / 19 in / 10 out | `vLLM-Omni` (Marlin MoE), `mlx-audio` / `mlx-vlm` |
| **[VibeVoice-1.5B](https://github.com/microsoft/VibeVoice)** | Qwen2.5-1.5B LLM + 7.5 Hz diffusion | 1.5B (+0.5B RT) | **MIT** | <8 GB | **Up to 4 speakers / 90 min** podcast tone; 0.5B RT for streaming | EN/ZH focus | PyTorch, `mlx-audio` |
| **[Fun-CosyVoice3-0.5B](https://huggingface.co/FunAudioLLM/Fun-CosyVoice3-0.5B-2512)** | AR Talker + Flow-Match (24 kHz) | 0.5B | **Apache 2.0** | ~4–10 GB | ~150 ms streaming; 3–30s cloning; style/dialect tags | 9+ + dialects | `vLLM-Omni`, `audio.cpp` / Metal |
| **[LongCat-AudioDiT-3.5B / DiT2-AR-2.5B](https://github.com/meituan-longcat/LongCat-AudioDiT)** | DiT Flow-Match (3.5B NAR) / Block-AR (2.5B) | 3.5B / 2.5B | **MIT** *(UMT5 Apache 2.0)* | Fits <24 GB BF16 | NAR non-streaming; DiT2 2–16 step (7–20× faster) | ZH/EN focus | PyTorch/CUDA, `mlx-audio` |
| **[NVIDIA PersonaPlex-7B-v1](https://github.com/NVIDIA/personaplex)** | Full-duplex Moshi (Temporal+Depth + Mimi) | 7B | **NVIDIA Open Model** (gated) + CC-BY-4.0 | ~16 GB+ | Full-duplex 80 ms frames, hybrid role + voice prompt | EN only | CUDA/PyTorch |
| **[IndexTTS-2 / 2.5](https://github.com/index-tts/index-tts)** | AR GPT-backbone TTS | ~0.8B (2.5) | **Custom `bilibili Model Use License`** *(free <100M MAU or <1B CNY rev; no training competing AI)* | ~6 GB+ | Duration control, timbre-emotion decoupling | ZH, EN, JA, ES, AR | PyTorch |
| **[k2-fsa/OmniVoice](https://github.com/k2-fsa/OmniVoice)** | Non-AR Diffusion LM (24 kHz) | 0.6B | **Code Apache 2.0; PRE-TRAINED WEIGHTS `CC-BY-NC` (NON-COMMERCIAL!)** + tokenizer terms | <4–6 GB | ~0.025 RTF (~40× RT); **646 langs/dialects** | 646 langs/dialects | `vLLM-Omni`, `mlx-audio`, `omnivoice.cpp` |
| **[Breeze-TTS-2](https://huggingface.co/BreezeBlue/Breeze-TTS-2)** | T5Gemma2 + Qwen3 + Depth Dec | ~3.5B | **Code Apache 2.0; WEIGHTS `R&NC v1.1` (NON-COMMERCIAL!)** | ~7.7 GiB eager / ~14.4 GiB `--fast-all` | <40 ms TTFA (H100); VoiceDesign, Direction, S0–S9 tags | EN, ZH | `vLLM-Omni`, `audio.cpp`, `mlx-audio` |
| **[Voxtral-4B-TTS-2603](https://huggingface.co/mistralai/Voxtral-4B-TTS-2603)** | Hybrid AR + Flow-Match (24 kHz) | ~4B | **`CC-BY-NC 4.0` (NON-COMMERCIAL!)** | ≥16 GB BF16 | Ultra-low latency; 3s clone + **20 built-in preset voices** | 9 langs | `vLLM-Omni`, `voxtral-tts.c`, `mlx-audio` |
| **[Fish Audio S2 Pro](https://huggingface.co/fishaudio/s2-pro)** | Dual-AR (4B + 400M) + DAC (44.1 kHz) | ~4.4B | **Fish Research License (NON-COMMERCIAL!)** | ~12–16 GB+ | AA Elo ~1,101; expressive streaming | Multi | `vLLM-Omni`, `mlx-audio-swift` |
| **[Higgs Audio v2](https://github.com/boson-ai/higgs-audio)** | Llama-3.2-3B + DualFFN (24 kHz) | ~5.8B | **Boson Community** *(Llama 3; **100k AAU/yr cap** + NC research)* | ~12–16 GB FP16 | Delay-pattern streaming, multi-context prosody | Multi | PyTorch, `mlx-audio` |
| **[Orpheus-3B](https://huggingface.co/canopylabs/orpheus-3b-0.1-ft)** *(2025 baseline)* | True AR Llama-3.2 Speech LLM | 3B | Tagged Apache 2.0, **inherits Llama 3.2 derivative terms** | ~2–2.5 GB Q4 + SNAC | `<laugh>`, `<sigh>` expressiveness (mostly eclipsed by 2026 wave) | EN + multi variants | `orpheus-cpp`, `llama.cpp`, `mlx-audio-swift` |

---

## 4. Master Open-Source STT / ASR Catalog (December 2026)

### 4A. Edge / CPU / Mobile-Capable STT

| Model | Arch Type | Params / Quant RAM | Verified License & Caveats | Key WER | Speed / Streaming vs. Batch | Languages & Features | Best Runtimes |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **[Parakeet TDT 0.6B v2/v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3)** | Non-LLM (FastConformer-TDT) | 0.6B (~630 MiB INT8 disk; ~1.3–1.8 GB CPU RSS; smaller CoreML chunked) | **CC-BY-4.0** *(runtime Apache 2.0)* | **6.05%** (v2) / **6.32–6.34%** (v3) OASR avg | Batch; **0.02–0.03 RTF** (M4/M5 CPU), **0.15–0.21 RTF** (x86); >100× RTFx on iPad M5 ANE | v2 EN; v3 **25 EU langs**; native word timestamps, PnC/ITN | `sherpa-onnx` INT8, `FluidAudio` (CoreML/ANE), `mlx-audio-swift`, `transcribe.cpp` |
| **[Moonshine v2 (`moonshine-streaming`)](https://huggingface.co/collections/UsefulSensors/moonshine-streaming)** | Non-LLM (sliding-window enc-dec) | **34M / 123M / 245M** (<1 GB RAM) | **MIT** | **6.65%** (245M) / **7.84%** (123M) / **12.00%** (34M) | **Native true streaming** (~107–130 ms chunk latency, no 30s pad) | EN primary + DE/ES/AR/JA/ZH streaming ckpts | ONNX, `sherpa-onnx`, `transcribe.cpp` |
| **[Nemotron 3.5 ASR Streaming 0.6B](https://huggingface.co/nvidia/nemotron-3.5-asr-streaming-0.6b)** *(+ `en-0.6b`)* | Non-LLM (cache-aware FastConformer-RNNT) | 0.6B (INT8 ONNX) | `3.5`: **OpenMDW-1.1**; `en`: NVIDIA Open Model | `3.5`: ~8.84% FLEURS primary; `en`: ~6.93% (@1.12s) | **Native true streaming** (80 ms–1.12s chunks) | **40 lang-locales** (`en-0.6b`: EN); PnC, auto LID | `sherpa-onnx` INT8 |
| **[Cohere Transcribe 2 Nano](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano)** *(Dec 7, 2026)* | Non-LLM (FastConformer + GQA dec) | 450M (<1 GB Q) | **Apache 2.0** | **5.22%** avg EN (Cohere eval) | Fast edge/laptop batch *(ONNX/GGUF ports maturing)* | **14 langs**, **10 ms word timestamps**, verbatim/clean | ONNX, CoreML, `mlx-audio-swift`, GGUF |
| **[Granite Speech 5.0 470M TurboCTC](https://huggingface.co/ibm-granite/granite-speech-5.0-470m-turboctc)** | Non-LLM (NAR Conformer-CTC) | 470M (~0.5 GB INT8 ONNX) | **Apache 2.0** *(avoid `-nc` = **CC-BY-NC-SA-4.0**!)* | **~5.00–5.51%** agg. WER | Blazing NAR encoder-only batch | **7 langs**, native PnC | ONNX Runtime INT8 |
| **[Streaming Zipformer (`k2-fsa`)](https://github.com/k2-fsa/sherpa-onnx)** | Non-LLM (Zipformer-Transducer) | ~14–60M (tens of MB INT8) | **Apache 2.0** | Competitive causal streaming | **RTF ~0.05–0.15**; **native true streaming** (RPi / iPhone 12 / QNN) | EN, ZH, bilingual ZH-EN | `sherpa-onnx` INT8 (+ QNN HTP selected ckpts) |
| **[Whisper `tiny`/`base`/`small`/`large-v3-turbo`](https://github.com/ggml-org/whisper.cpp)** | Non-LLM (Seq2seq Transformer) | 39M / 74M / 244M / 809M (**RAM: 273 MB / 388 MB / 852 MB / 1.1–2.2 GB**) | **MIT** | `turbo`: **~7.83%** OASR avg | Batch (30s pad, needs VAD); `turbo` ~0.9–1.0 RTF 8-core x86 | **99 langs** + EN translation | `whisper.cpp` (CoreML ANE enc.), `faster-whisper`, `mlx-audio-swift` |
| **[SenseVoiceSmall](https://github.com/k2-fsa/sherpa-onnx)** | Non-LLM (NAR encoder-only) | ~200M est. (compact INT8) | **FunASR `MODEL_LICENSE` v1.1** *(commercial w/ attrib.; **not** Apache 2.0)* | Strong CJK/EN | ~5× faster than Whisper-Small; **RTF ≪ 0.1 on S25 Ultra QNN HTP** | ZH, Yue, EN, JA, KO + **emotion/LID/events** | `sherpa-onnx` (INT8 / **QNN HTP**), `FluidAudio` |
| **[Canary-1B-v2](https://huggingface.co/nvidia/canary-1b-v2)** | Non-LLM (Conformer enc-dec) | 1B (Q4_K_M GGUF) | **CC-BY-4.0** | LS clean ~1.91–1.92% | Batch / AST | 25 EU langs + AST + PnC + timestamps | `transcribe.cpp` GGUF |
| **[Qwen3-ASR-0.6B / 1.7B](https://github.com/QwenLM/Qwen3-ASR)** | **True Audio-LLM** | 0.6B (~2.9–3.5 GB proc peak); 1.7B (~3.19–4.1 GB peak) | **Apache 2.0** | **~6.31%** (0.6B) / **~5.76%** (1.7B) OASR avg | 0.6B: ~0.55× M1 / ~0.71–0.97× N100; 1.7B: **~0.44–0.46× RTF on SD 8 Elite!** | **52 langs/dialects** + auto LID + singing; companion `ForcedAligner-0.6B` | ONNX INT8, GGUF, `.oasr`, `mlx-audio-swift` |
| **[Fun-ASR-Nano-2512](https://huggingface.co/FunAudioLLM/Fun-ASR-Nano-2512)** | **True Audio-LLM** (`Qwen3-0.6B` dec) | ~0.8B (INT8 ONNX bundle) | **Apache 2.0** *(per HF/GitHub card; verify at download)* | Strong noisy/far-field/dialects | Batch; RTF < 1.0 desktop/mobile | **31 langs + dialects**, lyrics, noise | `sherpa-onnx` INT8 |
| **[Granite Speech 5.0 2B](https://huggingface.co/ibm-granite/granite-speech-5.0-2b)** | **Hybrid Speech-LLM** | ~2B (`q4` ONNX; ~4.7–6 GB BF16) | **Apache 2.0** *(avoid `-nc`!)* | **5.06%** OASR avg | Batch / chunked | 6 ASR + AST + **keyword biasing (up to 2,000 terms)** | ONNX Runtime (`q4`), vLLM, `mlx-audio` |
| **[Voxtral Mini 4B Realtime](https://huggingface.co/ggml-org/Voxtral-Mini-4B-Realtime-2602-GGUF)** | **True Streaming Audio-LLM** | ~4B (Q4 ~2.8–3.5 GB RAM; BF16 ~8–16 GB) | **Apache 2.0** | EN **4.90%**, FLEURS **8.72%** @480 ms (6.73% @2400 ms) | **Native live streaming** (80–2400 ms delay); RTF < 1.0 capable CPUs | **13 langs** | `voxtral.c` (pure C), `llama.cpp`, `mlx-audio-swift` |
| **[Gemma 4 E2B-it / E4B-it](https://huggingface.co/google/gemma-4-E2B-it)** | **True Multimodal LLM** | E2B: 2.3B eff/5.1B tot; E4B: 4.5B eff/8B tot | **Apache 2.0** *(native audio is **NOT** on 26B/31B!)* | LS clean ~3.1–3.9% | Batch (30s clips, 128K ctx); ~15–40 tok/s CPU | **35+ audio langs**; Q&A, summary, translation | `llama.cpp` (audio GGUF + `mmproj`), MLX |

*CPU/Mobile Diarization Note:* None of the models in Table 4A perform built-in multi-speaker diarization. On CPU/mobile, pair timestamps + Silero VAD with `sherpa-onnx` speaker diarization (segmentation + WeSpeaker ResNet INT8 embeddings).

---

### 4B. Frontier / GPU / High-Memory STT / Audio-LLMs

| Model | Arch Type | Params | Verified License | Key WER / Benchmarks | Streaming / Long-Form / Special Features | Memory (BF16 → Quant) | Best Runtimes |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **[Cohere Transcribe 2.0](https://huggingface.co/CohereLabs/cohere-transcribe-2.0)** | Frontier ASR (FastConformer + GQA) | 2B | **Apache 2.0** | **~4.39–4.97%** EN (OASR LB); **~2.99%** FLEURS 14-lang | Batch/vLLM; auto-chunked, word timestamps, verbatim/clean | ~4–6 GB BF16 | vLLM, `mlx-audio` |
| **[Granite Speech 5.0 2B](https://huggingface.co/ibm-granite/granite-speech-5.0-2b)** *(+ `4.1-2b-plus`)* | Hybrid Speech-LLM | 2B | **Apache 2.0** | **~5.06%** EN (OASR LB) | Chunked; **2,000-term keyword biasing** + AST (`4.1`: speaker-attributed ASR + timestamps) | ~4.7–6 GB BF16 → ~1.2–2.5 GB INT4 | vLLM, GGUF, MLX |
| **[Voxtral-Mini-4B-Realtime-2602](https://huggingface.co/mistralai/Voxtral-Mini-4B-Realtime-2602)** | True Streaming Audio-LLM | ~4B | **Apache 2.0** | ~4.9% EN / ~8.7% FLEURS 13-lang @480 ms | **Native live streaming** (80–2400 ms); **131k ctx (~3 hrs)** | ~16 GB BF16 | vLLM (`/v1/realtime`), `mlx-audio` / `mlx-audio-swift` |
| **[Voxtral-Small-24B-2507](https://huggingface.co/mistralai/Voxtral-Small-24B-2507)** | True Audio-LLM | 24B | **Apache 2.0** | Top-tier 8-lang (EN/FR/DE/ES/IT/PT/NL/HI); Q&A, summary, tool calling | Batch/turn; **32k ctx (~30 min single pass)** | ~55–64 GB BF16; ~31–40 GB FP8; ~21–24 GB 4-bit | `mlx-audio` (M5 Max), vLLM |
| **[Microsoft VibeVoice-ASR](https://huggingface.co/microsoft/VibeVoice-ASR)** | True Long-Form Audio-LLM | ~8.7–9B | **MIT** | ~7.77% EN (OASR LB); 50+ langs | **60-min continuous single pass** (64k ctx); **joint Who/When/What diarization** + hotwords | **~17.3–19 GB BF16 wt** *(+64k ctx OOMs 24 GB!)*; **4-bit ~4.7–6.4 GB wt** | vLLM, PyTorch, `mlx-audio` |
| **[Qwen3-Omni-30B-A3B-Instruct](https://huggingface.co/Qwen/Qwen3-Omni-30B-A3B-Instruct)** | True Omni-Modal MoE LLM | ~31.7B / ~3.3B active | **Apache 2.0** | Open-SOTA audio/AV; 19 speech langs | Streaming capable; **up to 40 min** | ~63–81 GB BF16; ~43 GB FP8; ~16–24 GB INT4 | vLLM, `mlx-audio` / `mlx-vlm` |
| **[MiMo-V2.5-ASR](https://huggingface.co/XiaomiMiMo/MiMo-V2.5-ASR)** | True Audio-LLM / Large ASR | 8B | **MIT** | **~5.73%** EN; strong Mandarin/dialects/code-switch/lyrics | Streaming via `mimo-asr-vllm`; parallel pause-slicing | **~24 GB BF16**; **~18 GB FP8**; INT4 MLX | `mimo-asr-vllm`, `mlx-audio` |
| **[Qwen3-ASR-1.7B](https://huggingface.co/Qwen/Qwen3-ASR-1.7B)** | Audio-LLM-derived All-in-One ASR | 1.7B | **Apache 2.0** | **~5.76%** EN; **52 langs/dialects** + singing | **Unified streaming & offline**; `ForcedAligner-0.6B` (5 min, 11 langs) | ~4–6 GB BF16 | vLLM, `mlx-audio` / `mlx-audio-swift` |
| **[Canary-Qwen-2.5B](https://huggingface.co/nvidia/canary-qwen-2.5b)** | Hybrid SALM | 2.5B | **CC-BY-4.0** | **~5.63%** EN (OASR LB); dual ASR + Q&A | Batch (≤40s chunks), ~418× RTFx | ~6–10 GB BF16 | NeMo |
| **[FireRedASR2-LLM](https://huggingface.co/FireRedTeam/FireRedASR2-LLM)** | True LLM-ASR | 8B+ | **Apache 2.0** | **2.89% avg CER** Mandarin; 11.55% 19 CN dialects | Batch (`FireRedASR2S` adds VAD/LID/Punc) | ~17–22+ GB BF16; ~6–8.5 GB INT4 | PyTorch, vLLM, MLX |
| **[MiniCPM-o-4_5](https://huggingface.co/openbmb/MiniCPM-o-4_5)** | Full-duplex Omni LLM | ~9B–9.4B | **Apache 2.0** | Strong multimodal/speech streaming | Full-duplex live streaming | Quant ~6–12 GB; BF16 ~19–22+ GB | `vllm-omni`, `mlx-vlm` (4-bit) |
| **[Phi-4-multimodal-instruct](https://huggingface.co/microsoft/Phi-4-multimodal-instruct)** | Multimodal Audio-LLM | 5.6B | **MIT** | Strong ASR, AST, speech Q&A/summarization | Batch | ~12–14 GB BF16 | PyTorch/vLLM, MLX |

*(Additional notable open-weight GPU models: **`Kimi-Audio-7B-Instruct`** [Apache 2.0], **`Step-Audio 2 mini`** [Apache 2.0], **`GLM-ASR-Nano-2512`** [~1.5B–2.3B, dialects/whispered speech], **`Gemma 4 12B Unified`** [Apache 2.0 native audio], plus fast non-LLM baselines **`Parakeet TDT 0.6B v3`** [~3,300+ RTFx batched GPU] and **`Whisper Large-v3 / Turbo`** [99 langs].)*

---

## 5. Per-Device Implementation & Feasibility Matrix

### Device 1: Mac with Apple M5 Max *(36 / 48 / 64 / 128 GB Unified Memory)*

- **Best Overall Role:** Flagship local powerhouse, **only single-node host** for unquantized 24B–31B Audio/Omni-LLMs and 4-bit `ZONOS3-Small` (128 GB), and ideal **LAN Audio Hub** (`mlx-audio` OpenAI-compatible API).
- **Recommended Runtime Stack:** `mlx-audio` (Python CLI/server), `Neywa-Labs/mlx-audio-swift`, `mlx-vlm`, `mlx-whisper`, `FluidAudio` (for low-power ANE ASR), `llama.cpp`/Metal.

| Task | Best Commercial-Safe Pick | Best True-LLM / Frontier Pick | Borderline / Tier Caveat | Hard Limits |
| :--- | :--- | :--- | :--- | :--- |
| **TTS** | **`Qwen3-TTS-1.7B`** (Apache 2.0) or **`Ming-3.0-tts-tiny`** (MIT) | **`ZONOS3-Small`** (61B/3.9B MoE, **Apache 2.0**) on **128 GB** (4-bit ~41–48 GB); **`Fish Audio Drama 3`** (35B MoE, <USD 500k rev, no API resale) on **64/128 GB** (4/8-bit) | On **36/48 GB** M5 Max, stick to ≤8B models (`MOSS-TTS` 8B, `Ming-3.0-tts-tiny`, `Qwen3-TTS`) or 4-bit `Drama 3` (tight on 36 GB). **64 GB** is tight for 4-bit `ZONOS3-Small`. | Full BF16 `ZONOS3-Small` (~152 GB total) exceeds even 128 GB. |
| **STT** | **`Cohere Transcribe 2.0`** (2B, Apache 2.0) or **`Granite Speech 5.0 2B`** (Apache 2.0, 2,000-term biasing) | **`Voxtral-Small-24B-2507`** (BF16 on **64/128 GB**, Apache 2.0); **`Qwen3-Omni-30B-A3B-Instruct`** (BF16 on **128 GB**, Apache 2.0); **`VibeVoice-ASR`** (60-min diarization, MIT) | On **36 GB**, quantize `Voxtral-Small-24B` & `Qwen3-Omni-30B-A3B` to 4-bit. | Avoid high-concurrency multi-user batched serving (use CUDA GPU for heavy throughput). |

---

### Device 2: Laptop with NVIDIA RTX 5090 Mobile *(24 GB GDDR7, 896 GB/s, `sm_120`, 95–175 W)*

- **Best Overall Role:** Lowest-latency real-time streaming, highest CUDA throughput/concurrency, and strong **LAN Audio Hub** (`vLLM-Omni` / `SGLang-Omni` / `TensorRT-Edge-LLM`).
- **CRITICAL DIFFERENCE VS. DESKTOP 5090:** **24 GB VRAM (not 32 GB)** and **half the memory bandwidth (896 vs. 1,792 GB/s)**. Budget **~20–21 GB max** for weights + KV cache + vocoder/CUDA graphs. Also **no native upstream FlashAttention-4** on `sm_120` — use **FA2-Triton / FlashInfer** on CUDA 12.8+ with `TORCH_CUDA_ARCH_LIST="12.0"`.

| Task | Best Commercial-Safe Pick | Best True-LLM / Frontier Pick | Requires Quantization / Chunking (vs. 32 GB Desktop) | OOM / Does NOT Fit Single 24 GB GPU |
| :--- | :--- | :--- | :--- | :--- |
| **TTS** | **`Qwen3-TTS-1.7B`** (BF16, Apache 2.0, ultra-low TTFA) · **`VoxCPM2`** (2B, 48 kHz, ~8 GB, Apache 2.0) · **`Ming-3.0-tts-tiny`** (7.9B MoE, BF16/8-bit, **MIT**) | **`MOSS-TTS / TTSD v1.5`** (8B, Apache 2.0) in **Q8_0 (~12–14 GB)** for multi-speaker dialogue | **`MOSS-TTS` BF16** (~22–24 GB cloning peak → **use Q8_0!**) · **`Drama 3` int4** (~20.8 GB, only ~3 GB headroom; CPU expert offload safer) · **`Qwen3-Omni-30B-A3B` AWQ-4bit** (24–32 GB total → strict context cap or partial offload) | **`ZONOS3-Small`** (4-bit ~41–48 GB) · **`Drama 3` FP8/FP16** (~37–78 GB) · **`Qwen3-Omni` BF16/FP8** |
| **STT** | **`Cohere Transcribe 2.0`** (2B, BF16, Apache 2.0) · **`Granite Speech 5.0 2B`** (BF16, Apache 2.0) · **`Qwen3-ASR-1.7B`** (BF16, Apache 2.0) | **`Voxtral-Mini-4B-Realtime-2602`** (BF16 ~16 GB, Apache 2.0; ~8 GB KV headroom, moderate concurrency) | **`VibeVoice-ASR`:** BF16 (~17.3–19 GB wt) **OOMs at 60-min single pass!** Use **4-bit (~4.7–6.4 GB wt)** for true 60-min pass, or chunk BF16 to 15–20 min + FA2 · **`MiMo-V2.5-ASR` (8B):** switch BF16 (~24 GB) → **FP8 (~18 GB)** · **`FireRedASR2-LLM` (8B+):** use **INT4** for heavy batch/long audio | **`Voxtral-Small-24B`** BF16/FP8 (4-bit barely fits ~21–24 GB short ctx only) · **`Qwen3-Omni-30B-A3B`** BF16/FP8 (INT4 very tight) |

---

### Device 3: iPad Pro with Apple M5 *(12 GB or 16 GB Unified, 153.6 GB/s, iPadOS 26)*

- **Best Overall Role:** Capable portable on-device workstation — runs **small-to-medium quantized Speech LLMs** cleanly while still benefiting from ANE ultra-low-power ASR.
- **Required Setup:** Enable `com.apple.developer.kernel.increased-memory-limit` entitlement, set `MLX.Memory.cacheLimit`, query `os_proc_available_memory()`, and prefer **CPU (`sherpa-onnx`/`xn-ptts`) or CoreML/ANE** for background/lock-screen audio.
- **Budget:** **~8–9 GB** (12 GB iPad) / **~11–12 GB** (16 GB iPad).

| Task | Smooth / Best Daily Picks | Good True-LLM Picks (`mlx-audio-swift`) | Borderline (16 GB + Entitlement Only) | Do NOT Attempt (Jetsam / Too Slow) |
| :--- | :--- | :--- | :--- | :--- |
| **TTS** | **`Kokoro-82M`** (Apache 2.0) · **`Supertonic 3`** (OpenRAIL-M, 31 langs) · **`Gradium Phonon 31M`** (Apache 2.0 EN, single-digit ms TTFA) · **`Pocket TTS`** (MIT/CC-BY-4.0) | **`Qwen3-TTS-0.6B`** (12/16 GB) & **`1.7B` 4/8-bit** (Apache 2.0, sweet spot on 16 GB) · **`Ming-3.0-tts-0.5B`** (MIT) · **`Soprano-1.1-80M`** (Apache 2.0) · **`NeuTTS Air/2E`** · **`VibeVoice-0.5B RT`** (MIT) | **`Ming-3.0-tts-tiny` 8-bit** (~9.5–11 GB) · **`MOSS-TTS` Q4_K_M** (~7.3–9 GB, poor live UX) · **`Fish Audio S2 Pro` 4-bit** *(non-comm!)* | `ZONOS3-Small`, `Drama 3`, `Qwen3-Omni-30B-A3B`, `MOSS-TTS` BF16/Q8 |
| **STT** | **`Parakeet TDT 0.6B v3`** (`FluidAudio` CoreML/ANE, **>100× RTFx**, CC-BY-4.0) · **`Parakeet EOU 120M`** (live EN) · **`Whisper Large-v3-Turbo`** (99 langs, MIT) · **`SenseVoiceSmall`** | **`Qwen3-ASR-1.7B` (4/5/8-bit)** (Apache 2.0, 52 langs/dialects) · **`Cohere Transcribe 2 Nano`** (450M, Apache 2.0) · **`Granite Speech 5.0 2B` (4/8-bit)** · **`Voxtral Mini 4B Realtime` (Q4)** (best live streaming LLM) · **`Gemma 4 E2B`** (`E4B` on 16 GB) | **`VibeVoice-ASR` 4-bit** (~4.7–6.4 GB wt — **chunked only, NOT 60-min single pass!**) | `Voxtral-Small-24B`, `Qwen3-Omni-30B-A3B`, `MiMo-V2.5-ASR` BF16, `FireRedASR2-LLM` BF16 |

---

### Device 4: Samsung Galaxy S25 Ultra *(Snapdragon 8 Elite, 12 GB Global / 16 GB Select 1 TB, Hexagon NPU)*

- **Best Overall Role:** Very capable Android flagship — runs **fast NPU/INT8 specialized speech models** effortlessly and **0.6B–2B Audio-LLMs** smoothly (with honest latency expectations on larger AR decoders).
- **Recommended Runtime Stack:** `sherpa-onnx` (CPU INT8 + **QNN HTP** static-shape binaries), **LiteRT + QNN Delegate**, **ExecuTorch** (`.pte`), ONNX Runtime Mobile, `llama.cpp`, `xn-ptts`.

| Task | Smooth / Best Daily Picks | True-LLM Picks | Borderline (RAM OK, Speed/Thermals Tight) | Do NOT Attempt |
| :--- | :--- | :--- | :--- | :--- |
| **TTS** | **`Kokoro-82M`** (`sherpa-onnx` INT8 / **LiteRT+QNN**, RTF <0.5, Apache 2.0) · **`Supertonic 3`** (31 langs, LiteRT+QNN, OpenRAIL-M) · **`ZipVoice-Distill`** (LibriTTS CC-BY-4.0 cloning) | **`Gradium Phonon 31M`** (`xn-ptts`, Apache 2.0 EN) · **`Pocket TTS`** (100M / distilled, MIT/CC-BY-4.0) · **`Soprano-1.1-80M`** · **`NeuTTS Air / 2E`** (`llama.cpp` Q4, Apache 2.0) | **`Qwen3-TTS-0.6B`** (~1.2× RTF CPU) · **`Qwen3-TTS-1.7B`** (chunked ExecuTorch) · **`Kitten-TTS 2` 1.7B Ternary** (Stellon <USD 1M) · **`Orpheus 3B` Q4** (slow RTF >1.0) | `Drama 3`, `ZONOS3-Small`, `MOSS-TTS` 8B, `Qwen3-Omni-30B-A3B` |
| **STT** | **`Parakeet TDT 0.6B v2/v3`** (`sherpa-onnx` CPU INT8, CC-BY-4.0) · **`Nemotron 3.5 ASR Streaming 0.6B`** (40 locales, OpenMDW-1.1) · **`Moonshine v2`** (all sizes, MIT) · **`SenseVoiceSmall`** (**QNN HTP**, `RTF ≪ 0.1`, `MODEL_LICENSE` v1.1) · **`Whisper Large-v3-Turbo`** (Q5/INT8) | **`Qwen3-ASR-1.7B`** (**~0.44–0.46 RTF, ~3.19 GB peak RAM verified on SD 8 Elite!**, Apache 2.0) · **`Qwen3-ASR-0.6B`** · **`Fun-ASR-Nano-2512`** · **`Gemma 4 E2B-it`** (Q4 + `mmproj`) | **`Granite Speech 5.0 2B`** (`q4`, slower CPU) · **`Voxtral Mini 4B Realtime`** (Q4 ~2.8–3.5 GB; heavy sustained BW/heat) · **`Gemma 4 E4B-it`** (12 GB tight; better on 16 GB) | `VibeVoice-ASR` 9B, `MiMo-V2.5-ASR` 8B, `Voxtral-Small-24B`, `Qwen3-Omni-30B-A3B` |

---

### Device 5: Regular iPhone 12 *(Apple A14 Bionic, 4 GB Total RAM, Strict Jetsam ~1.8–2.2 GB Hard Cap)*

- **Best Overall Role:** Ultra-constrained edge client. **Prioritize ≤500 MB peak RAM, CPU or CoreML/ANE execution, and aggressive memory cleanup.** Keep Audio-LLMs off-device (use LAN hub if LLM features are needed).
- **Recommended Runtime Stack:** `sherpa-onnx` INT8, `xn-ptts`, `FluidAudio` CoreML ANE (with strict `@autoreleasepool` chunking), `whisper.cpp` CoreML ANE (`tiny`/`base` only).

| Task | Smooth & Jetsam-Safe (Recommended) | Borderline (Test Real Device + Thermals!) | Guaranteed OOM / Jetsam Kill (`SIGKILL -9`) |
| :--- | :--- | :--- | :--- |
| **TTS** | **`Gradium Phonon 31M`** (`xn-ptts`, ~85 MB, Apache 2.0 EN) · **`Pocket TTS`** (100M or **distilled 1.9M–18.2M**, MIT/CC-BY-4.0) · **`Soprano-1.1-80M`** (CPU/GGUF, Apache 2.0) · **`Kokoro-82M` INT8** (`sherpa-onnx`, Apache 2.0) · **`Supertonic 3` INT8** (31 langs, OpenRAIL-M) · **`Piper`** (GPL-3.0) / **`KittenTTS Pico-Nano`** | **`Kokoro-82M` FP32** (~1.3 RTF thermal) · **`ZipVoice-Distill`** (ODE spike) · **`NeuTTS Air/2E/Nano`** (heat/battery + tight RAM) · **`OuteTTS-1.0-0.6B`** (tight w/ DAC) · **`Qwen3-TTS-0.6B` INT8** (only ~0.3–0.6 GB headroom — **very risky!**) | **`Qwen3-TTS-1.7B`**, **`Qwen3-TTS-0.6B` unquant**, **`Kitten-TTS 2` 1.7B**, **`Orpheus 3B`**, and **all GPU/MoE TTS models** |
| **STT** | **`Streaming Zipformer`** (`sherpa-onnx` INT8, tens of MB, Apache 2.0) · **`Moonshine v2 Tiny/Small`** (34M/123M, MIT, best voice-agent latency) · **`SenseVoiceSmall` INT8** (`MODEL_LICENSE` v1.1) · **`whisper.cpp` `tiny` (~273 MB) / `base` (~388 MB)** *(CoreML ANE enc; safest 99-lang fallback!)* | **`Moonshine v2 Medium` (245M)** (verify KV peak) · **`Parakeet TDT 0.6B`** *only* via **`FluidAudio` CoreML quantized + chunking** *(**avoid** `sherpa-onnx` CPU ~1.3–1.8 GB RSS!)* · **`Nemotron Streaming 0.6B`** · **`Cohere Transcribe 2 Nano`** (450M) · **`Granite 5.0 470M TurboCTC`** · **`Whisper small`** (~852 MB + CoreML ctx — close background apps!) | **ALL Audio-LLMs** (`Qwen3-ASR-0.6B/1.7B`, `Granite 2B`, `Voxtral 4B`, `Gemma 4 E2B+`, `VibeVoice-ASR`, etc.) · **`Whisper medium` / `large-v3-turbo` / `large-v3`** (~1.5–3.9 GB) |

---

## 6. Multi-Device Architecture Patterns

When shipping across all 5 devices, pick one of these three topologies:

### Pattern A — Local-Hub + Thin-Client Hybrid *(Highest Quality Everywhere)*
- **Server:** Run **Mac M5 Max** (`mlx-audio` server) or **RTX 5090 Laptop** (`vLLM-Omni` / `SGLang-Omni`) exposing OpenAI-compatible `/v1/audio/speech`, `/v1/audio/transcriptions`, and `/v1/realtime`.
- **Clients:** **iPhone 12**, **S25 Ultra**, and **iPad Pro M5** hit the LAN/Tailscale hub for frontier LLMs (`Qwen3-TTS-1.7B`, `Ming-3.0-tts`, `Drama 3`, `ZONOS3-Small`, `Voxtral-Mini-4B-Realtime`, `VibeVoice-ASR`), with tiny on-device fallback models (`Phonon 31M` + `Moonshine v2 Small` / `whisper.cpp base`) when offline.
- **Pros:** Same frontier voice/accuracy on iPhone 12 as on M5 Max; zero mobile thermal/battery drain. **Cons:** Requires LAN/connectivity for frontier tier.

### Pattern B — Tiered Fully On-Device Stack *(100% Offline, Best UX per Device)*
Abstract behind a single `TTSEngine` / `STTEngine` interface and bundle tier-appropriate models:
- **Desktop/Laptop Tier (M5 Max / 5090 Laptop):** `Qwen3-TTS-1.7B` or `Ming-3.0-tts-tiny` (TTS) + `Cohere Transcribe 2.0` / `Granite 5.0 2B` / `Voxtral-Mini-4B-Realtime` (STT).
- **Flagship Mobile/Tablet Tier (iPad Pro M5 / S25 Ultra):** `Qwen3-TTS-0.6B` / `Kokoro-82M` / `Pocket TTS` (TTS) + `Parakeet TDT 0.6B v3` / `Qwen3-ASR-1.7B` (STT).
- **Constrained Edge Tier (iPhone 12):** `Gradium Phonon 31M` / `Pocket TTS` / `Kokoro-82M INT8` (TTS) + `Moonshine v2 Small` / `Streaming Zipformer` / `whisper.cpp base` (STT).

### Pattern C — Unified Minimal Cross-Platform Stack *(Lowest Maintenance)*
Use **one shared runtime family (`sherpa-onnx` INT8)** across all 5 devices:
- **TTS:** **`Kokoro-82M`** (Apache 2.0, 9 langs) or **`Supertonic 3`** (OpenRAIL-M, 31 langs) — runs smoothly on **every single device**, including iPhone 12.
- **STT:** **`Streaming Zipformer`** or **`Moonshine v2 Small`** for live streaming + **`Whisper base` / `Parakeet TDT 0.6B`** (device-gated) for batch.
- **Pros:** Single model behavior, single licensing audit, tiny maintenance cost. **Cons:** Leaves substantial quality & LLM-feature headroom unused on M5 Max / RTX 5090 Laptop.

---

## 7. Decision Rubric & Scoring Checklist (For the Assessing LLM)

Copy and fill out this gate checklist for each candidate model before finalizing an architecture:

1. **License Check:**
   - Are *both* code **and** pre-trained weights permissively licensed (`Apache 2.0`, `MIT`, `CC-BY-4.0`)?
   - If not, do any restrictions (`CC-BY-NC`, `OpenRAIL-M`, `GPL-3.0`, `<USD 500k` rev / no hosted API resale, `<USD 1M` rev, `<100M MAU`, `Llama 3.2` terms, `MODEL_LICENSE v1.1`) block the target use case?
2. **Hard Memory Budget Check (Worst-Case Peak, Not Weight Size):**
   - Does `weights + KV cache + audio encoder/vocoder + OS/app overhead` fit inside:
     - **iPhone 12:** ≤ 1.5–1.8 GB (prefer ≤ 500 MB)
     - **iPad Pro M5:** ≤ 8–9 GB (12 GB) / ≤ 11–12 GB (16 GB) *with `increased-memory-limit`*
     - **S25 Ultra:** ≤ 4–8 GB (12 GB) / ≤ 6–12 GB (16 GB)
     - **RTX 5090 Laptop:** ≤ 20–21 GB (24 GB VRAM ceiling)
     - **Mac M5 Max:** ≤ 70–80% of 36 / 48 / 64 / 128 GB unified RAM
3. **Latency / Mode Check:**
   - Live conversational voice agent? Requires causal streaming (`TTFA ≤ 250 ms` TTS, chunked `≤ 500 ms` STT).
   - Offline transcription / podcast / dubbing? Batch/high-RTF wins.
4. **Feature Requirements Check:**
   - Need **zero-shot voice cloning**? (TTS)
   - Need **multi-speaker dialogue**? (TTS: `Drama 3`, `MOSS-TTSD v1.5`, `VibeVoice-1.5B`)
   - Need **built-in diarization**? (STT: `VibeVoice-ASR` or `Granite 4.1-2b-plus`; otherwise add `sherpa-onnx` WeSpeaker diarization)
   - Need **domain jargon / keyword biasing**? (STT: `Granite Speech 5.0 2B`, up to 2,000 terms)
   - Need **specific language / dialect / CJK / code-switching**?
5. **Background / Thermal / Packaging Check:**
   - iOS/iPadOS background audio required? Avoid Metal-only paths on lock screen; use CPU or CoreML/ANE.
   - Android NPU acceleration desired? Verify static fixed-shape compatibility for QNN HTP.
   - Total app bundle / OTA download budget acceptable?

---

## 8. Critical License, Hardware & Runtime Traps (Consolidated Red Flags)

### License Traps ("Code ≠ Weights!")
- **`k2-fsa/OmniVoice`:** Source code is Apache 2.0, **pre-trained weights are `CC-BY-NC` (non-commercial)** due to Emilia dataset (+ bundled tokenizer terms).
- **`Breeze-TTS-2`:** Apache 2.0 code, **`R&NC v1.1` non-commercial weights/outputs**.
- **`CrisperWhisper`:** MIT code, **non-commercial weights** (`_pro` is commercial).
- **`nvidia/audio-flamingo-3-hf`:** MIT code, **non-commercial NVIDIA OneWay weights**.
- **`gradium/phonon`:** `phonon-31m-en` is **Apache 2.0**, but larger **40M multilingual variants are `CC-BY-NC-4.0`**.
- **`ZipVoice`:** `LibriTTS` weights are **CC-BY-4.0**, **Emilia weights are `CC-BY-NC-4.0`**.
- **`OuteTTS`:** `OuteTTS-1.0-0.6B` is **Apache 2.0**, **`Llama-OuteTTS-1.0-1B` is `CC-BY-NC-SA-4.0`**.
- **`IBM Granite Speech 5.0`:** Standard `5.0-2b` and `470m-turboctc` are **Apache 2.0**; `-nc` variants (`5.0-470m-turboctc-nc`) are **`CC-BY-NC-SA-4.0`**.
- **`Voxtral-4B-TTS-2603`:** **`CC-BY-NC 4.0`** *(20 built-in preset voices)*.
- **`Fish Audio S2 Pro`:** **Non-commercial** Research License.
- **`SenseVoiceSmall`:** Custom FunASR **`MODEL_LICENSE` v1.1** (commercial w/ attribution, *not* Apache 2.0).
- **`OHF-Voice/piper1-gpl`:** **GPL-3.0-or-later** (copyleft; legacy MIT `rhasspy/piper` archived Oct 2025); per-voice dataset licenses vary.
- **`NeuTTS`:** `Air`/`2E` HF cards list Apache 2.0; `Nano`/later use **NeuTTS Open License v1.0/v1.1**; `NeuTTS-2M` is proprietary. Always check each repo's `LICENSE`.

### Revenue / Scale Caps & Derivative Terms
- **`Fish Audio Drama 3`:** Free under **USD 500k** revenue; **no hosted API resale**.
- **`Kitten-TTS 2` (1.7B Ternary):** Free under **USD 1M** annual revenue/funding; attribution required.
- **`IndexTTS-2 / 2.5`:** Free below **100M MAU / 1B CNY** annual revenue; prohibits training competing commercial AI.
- **`Higgs Audio v2`:** Boson Community / Llama 3 derivative (**100k AAU/yr cap**).
- **`Orpheus-3B`:** Tagged Apache 2.0, **inherits Llama 3.2 Community License derivative terms**.

### API-Only / Closed-Weight / Retired Models (Do Not Plan Self-Hosting)
- **`StepAudio 2.5 ASR` (4B):** Proprietary API-only.
- **`Qwen3.5-Omni` (Plus/Flash):** API-only via Alibaba Cloud Model Studio (use **`Qwen3-Omni-30B-A3B-Instruct`** for Apache 2.0 self-hosting).
- **`Chatterbox` (MIT):** Retired / unmaintained by Resemble AI as of mid/Aug 2026.
- **Google Gemma 4 audio note:** Native audio input exists on **`E2B`, `E4B`, and `12B Unified` only** — **not** on the 26B MoE / 31B Dense cards.

### Hardware & Runtime Gotchas
- **RTX 5090 Laptop ≠ Desktop:** **24 GB / 896 GB/s** (`GB203`), *not* 32 GB / 1,792 GB/s (`GB202`). Always switch `VibeVoice-ASR` to 4-bit for 60-min single pass, `MiMo-V2.5-ASR` to FP8, and `MOSS-TTS` to Q8_0 on the laptop GPU.
- **RTX 5090 `sm_120` FlashAttention-4:** Consumer/mobile Blackwell lacks `sm_100` TMEM / `tcgen05`. Upstream FlashAttention-4 fails natively — use **FA2 via Triton** or **FlashInfer** on CUDA 12.8+.
- **iOS/iPadOS Metal Contexts & Repo Rename:** Background/lock-screen playback can invalidate Metal contexts (keep CPU/CoreML fallback). Use canonical **`Neywa-Labs/mlx-audio-swift`** (modules `MLXAudioTTS` and `MLXAudioSTT`) rather than older `Blaizzy/mlx-audio-swift` URLs.
- **Android QNN HTP Static Shapes:** `sherpa-onnx` QNN Hexagon NPU requires fixed-length `.bin` context binaries (e.g., 5s/10s padding + upstream VAD).

---

## 9. Key Reference Repositories & Leaderboards

- **Leaderboards:** [HF Open ASR Leaderboard](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard) · [TTS Arena V2](https://huggingface.co/spaces/TTS-AGI/TTS-Arena-V2) · [Open TTS Leaderboard](https://huggingface.co/spaces/hf-audio/open_tts_leaderboard) · [Artificial Analysis](https://artificialanalysis.ai)
- **Apple / MLX / CoreML Runtimes:** [`Blaizzy/mlx-audio`](https://github.com/Blaizzy/mlx-audio) · [`Neywa-Labs/mlx-audio-swift`](https://github.com/Neywa-Labs/mlx-audio-swift) · [`FluidInference/FluidAudio`](https://github.com/FluidInference/FluidAudio) · [Apple `increased-memory-limit`](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.kernel.increased-memory-limit) · [`os_proc_available_memory`](https://developer.apple.com/documentation/kernel/os_proc_available_memory)
- **Cross-Platform / Mobile / CUDA Runtimes:** [`k2-fsa/sherpa-onnx`](https://github.com/k2-fsa/sherpa-onnx) · [`LiteRT Qualcomm NPU`](https://ai.google.dev/edge/litert/next/qualcomm) · [`ggml-org/whisper.cpp`](https://github.com/ggml-org/whisper.cpp) · [`ggml-org/llama.cpp`](https://github.com/ggml-org/llama.cpp) · [`vllm-project/vllm-omni`](https://github.com/vllm-project/vllm-omni) · [`gradium-ai/xn-ptts`](https://github.com/gradium-ai/xn-ptts) · [`antirez/voxtral.c`](https://github.com/antirez/voxtral.c)
- **Hardware Specs:** [Apple iPad Pro (M5)](https://www.apple.com/ipad-pro/specs/) · [NVIDIA GeForce RTX 50-Series Laptops](https://www.nvidia.com/en-us/geforce/laptops/50-series/) · [Notebookcheck RTX 5090 Laptop](https://www.notebookcheck.net/NVIDIA-GeForce-RTX-5090-Laptop-Benchmarks-and-Specs.934935.0.html)
