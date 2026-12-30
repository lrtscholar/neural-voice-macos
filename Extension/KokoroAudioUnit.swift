//
//  KokoroAudioUnit.swift
//  KokoroVoiceExtension v2.1 (Native Mac Edition)
//
//  AVSpeechSynthesisProviderAudioUnit subclass engineered purely for Apple Silicon:
//   - Local optimized KokoroSwift (zero per-phoneme/per-frame GPU syncs, gather alignment,
//     pre-fused ConvWeighted layers, pre-transposed BiLSTMs, cached STFT windows & G2P)
//   - Lock-free, real-time-safe audio playback buffer (no mutex/alloc/ARC on hot path)
//   - Zero-copy in-place Audio DSP (edge trim + cached raised-cosine seam fades + fast tanhf
//     soft-clipping written directly into the playback ring/buffer)
//   - Live sandboxed IPC via ~/Library/Application Support/KokoroVoice/config.json
//   - Prosody-safe dual-budget chunking (clause punctuation -> natural phrase conjunctions ->
//     word boundary fallback for long comma-less sentences)
//

import AVFoundation
import KokoroSwift
import MLX
import MLXUtilsLibrary
import NaturalLanguage
import OSLog
import Synchronization

public class KokoroAudioUnit: AVSpeechSynthesisProviderAudioUnit {

    private static let logger = Logger(subsystem: "com.vicnaum.kokorovoice", category: "AudioUnit")

    private struct SpeechChunk {
        let text: String
        let trailingCapSamples: Int
    }

    // MARK: - Audio plumbing

    private var outputBus: AUAudioUnitBus
    private var _outputBusses: AUAudioUnitBusArray!
    private var format: AVAudioFormat

    // MARK: - Kokoro engine (FP32 weights pre-warmed asynchronously on init)

    private var engine: KokoroTTS?
    private var voiceEmbeddings: [String: MLXArray] = [:]
    private var blendedEmbeddings: [String: MLXArray] = [:]
    private var lastAppliedCacheLimitMB: Int = -1
    private var fadeTableCache: [Int: [Float]] = [:]

    private static let sampleRate: Double = 24_000 // KokoroTTS.Constants.samplingRate

    private static let breathBoundaryWords: Set<String> = [
        "and", "but", "or", "so", "because", "while", "when", "which",
        "that", "with", "from", "into", "for", "where", "without", "before", "after"
    ]

    private static func samples(forMilliseconds ms: Double) -> Int {
        Int((ms / 1000.0) * sampleRate)
    }

    // MARK: - Playback buffer (real-time-safe producer→consumer hand-off)

    /// Max audio per utterance, in samples (~6 min at 24 kHz ≈ 35 MB).
    private static let audioCapacity = Int(sampleRate) * 360

    private let audioBuffer = UnsafeMutablePointer<Float>.allocate(capacity: KokoroAudioUnit.audioCapacity)

    private let availableCount = Atomic<Int>(0)   // samples ready to play (producer→render)
    private let producerDone = Atomic<Bool>(false)
    private let generation = Atomic<Int>(0)       // bumped per request/cancel to drop stale work
    private let cond = NSCondition()              // cold-path wait/signal ONLY (never the hot path)

    private var producerWritten = 0   // producer/synthQueue-thread only
    private var renderCursor = 0      // render-thread only
    private var renderGen = -1        // render-thread only

    private let synthQueue = DispatchQueue(
        label: "com.vicnaum.kokorovoice.synth", qos: .userInitiated
    )

    // MARK: - Lifecycle

    @objc
    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions) throws {

        let basicDescription = AudioStreamBasicDescription(
            mSampleRate: Self.sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 32,
            mReserved: 0
        )

        format = AVAudioFormat(
            cmAudioFormatDescription: try! CMAudioFormatDescription(
                audioStreamBasicDescription: basicDescription
            )
        )
        outputBus = try AUAudioUnitBus(format: format)

        try super.init(componentDescription: componentDescription, options: options)

        _outputBusses = AUAudioUnitBusArray(
            audioUnit: self,
            busType: .output,
            busses: [outputBus]
        )

        // Pre-warm FP32 model weights, Misaki G2P, and Metal shaders in the background
        // so the first user speech request starts fast.
        synthQueue.async { [weak self] in
            self?.warmUpEngine()
        }
    }

    deinit { audioBuffer.deallocate() }

    // MARK: - Voice catalog (9 system voices incl. live Kokoro Custom)

    public override var speechVoices: [AVSpeechSynthesisProviderVoice] {
        get { KokoroVoiceManifest.providerVoices() }
        set {}
    }

    public override var outputBusses: AUAudioUnitBusArray {
        _outputBusses
    }

    // MARK: - Engine loading, MLX cache policy, & pre-warming

    private func resourceBundle() -> Bundle {
        if Bundle.main.url(forResource: "kokoro-v1_0", withExtension: "safetensors") != nil {
            return Bundle.main
        }
        return Bundle(for: KokoroAudioUnit.self)
    }

    private func ensureEngineLoaded() -> Bool {
        if engine != nil, !voiceEmbeddings.isEmpty { return true }

        let bundle = resourceBundle()
        guard
            let modelURL = bundle.url(forResource: "kokoro-v1_0", withExtension: "safetensors"),
            let voicesURL = bundle.url(forResource: "voices", withExtension: "npz")
        else {
            Self.logger.error("KokoroVoice: model resources missing from extension bundle")
            return false
        }

        if engine == nil {
            engine = KokoroTTS(modelPath: modelURL)
        }
        if voiceEmbeddings.isEmpty {
            voiceEmbeddings = NpyzReader.read(fileFromPath: voicesURL) ?? [:]
        }
        return engine != nil && !voiceEmbeddings.isEmpty
    }

    private func applyMLXCachePolicy(targetMB rawTargetMB: Int, label: String) {
        let targetMB = min(max(rawTargetMB, 32), 1024)
        guard targetMB != lastAppliedCacheLimitMB else { return }
        let limitBytes = targetMB * 1024 * 1024
        MLX.GPU.set(cacheLimit: limitBytes)
        // Only flush Metal cache when lowering the limit on a profile/voice switch;
        // never thrash the allocator between normal utterances.
        if lastAppliedCacheLimitMB != -1 && targetMB < lastAppliedCacheLimitMB {
            MLX.GPU.clearCache()
        }
        lastAppliedCacheLimitMB = targetMB
        Self.logger.notice("KokoroVoice: applied MLX.GPU cacheLimit=\(targetMB, privacy: .public)MB for \(label, privacy: .public)")
    }

    private func warmUpEngine() {
        let t0 = CFAbsoluteTimeGetCurrent()
        let config = KokoroConfigStore.shared.reloadIfChanged()
        applyMLXCachePolicy(targetMB: config.latencyProfile.mlxCacheLimitMB, label: "profile=\(config.latencyProfile.rawValue)")
        guard ensureEngineLoaded(), let engine else { return }
        let defaultDef = KokoroVoiceManifest.voices[0]
        guard let embedding = resolvedEmbedding(cacheKey: defaultDef.identifier, components: defaultDef.components) else { return }
        let language: KokoroSwift.Language = defaultDef.isBritish ? .enGB : .enUS
        _ = try? engine.generateAudio(voice: embedding, language: language, text: "Hi.", speed: defaultDef.baseSpeed)
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        Self.logger.notice("KokoroVoice: warm-up complete in \(String(format: "%.0f", elapsedMs), privacy: .public)ms profile=\(config.latencyProfile.rawValue, privacy: .public) voice=\(defaultDef.identifier, privacy: .public)")
    }

    private func resolvedEmbedding(cacheKey: String, components: [(npzKey: String, weight: Float)]) -> MLXArray? {
        if let cached = blendedEmbeddings[cacheKey] {
            return cached
        }
        let valid = components.compactMap { component -> (MLXArray, Float)? in
            guard component.weight > 0, let emb = voiceEmbeddings[component.npzKey] else {
                return nil
            }
            return (emb, component.weight)
        }
        guard !valid.isEmpty else { return nil }

        let totalWeight = valid.reduce(Float(0)) { $0 + $1.1 }
        var combined = valid[0].0 * (valid[0].1 / totalWeight)
        for i in 1..<valid.count {
            combined = combined + valid[i].0 * (valid[i].1 / totalWeight)
        }
        MLX.eval(combined)

        if blendedEmbeddings.count > 32 {
            blendedEmbeddings = blendedEmbeddings.filter { !$0.key.hasPrefix("custom:") }
        }
        blendedEmbeddings[cacheKey] = combined
        return combined
    }

    // MARK: - Synthesis (streaming, dual-budget chunked, live config.json IPC)

    public override func synthesizeSpeechRequest(_ speechRequest: AVSpeechSynthesisProviderRequest) {
        let configSnapshot = KokoroConfigStore.shared.reloadIfChanged()
        let text = SSML.plainText(from: speechRequest.ssmlRepresentation, accuracy: configSnapshot.accuracy)
        let requestedSpeed = SSML.speedMultiplier(from: speechRequest.ssmlRepresentation)
        let voiceIdentifier = speechRequest.voice.identifier

        let gen = generation.wrappingAdd(1, ordering: .relaxed).newValue
        availableCount.store(0, ordering: .releasing)
        producerDone.store(false, ordering: .releasing)
        cond.lock(); cond.broadcast(); cond.unlock()

        guard !text.isEmpty else { finishSynthesis(generation: gen); return }

        let requestT0 = CFAbsoluteTimeGetCurrent()
        synthQueue.async { [weak self] in
            self?.runStreamingSynthesis(
                text: text,
                voiceIdentifier: voiceIdentifier,
                requestedSpeed: requestedSpeed,
                request: speechRequest,
                generation: gen,
                requestT0: requestT0
            )
        }
    }

    private func runStreamingSynthesis(text: String, voiceIdentifier: String, requestedSpeed: Float,
                                       request: AVSpeechSynthesisProviderRequest, generation gen: Int,
                                       requestT0: CFAbsoluteTime) {
        guard isCurrent(gen) else { return }
        producerWritten = 0

        // Live IPC: mtime-checked reload of ~/Library/Application Support/KokoroVoice/config.json
        let config = KokoroConfigStore.shared.reloadIfChanged()
        let definition = KokoroVoiceManifest.definition(forIdentifier: voiceIdentifier)
            ?? KokoroVoiceManifest.voices[0]
        let voiceSuffix = definition.identifier.split(separator: ".").last.map(String.init) ?? "heart_natural"
        let hasPerVoiceOverride = config.voiceSettings[voiceSuffix] != nil
        let defaultBaseSpeed = definition.isCustomSlot ? config.customVoice.clampedSpeed : definition.baseSpeed
        let tuning = config.effectiveTuning(forVoiceSuffix: voiceSuffix, fallbackBaseSpeed: defaultBaseSpeed)
        applyMLXCachePolicy(targetMB: tuning.clampedCacheMB, label: hasPerVoiceOverride ? "voice=\(voiceSuffix)/\(tuning.presetID)" : "profile=\(config.latencyProfile.rawValue)")

        guard ensureEngineLoaded(), let engine else { finishSynthesis(generation: gen); return }

        let embedding: MLXArray?
        let language: KokoroSwift.Language
        let voiceBaseSpeed: Float
        let voiceDescriptor: String

        if definition.isCustomSlot {
            let custom = config.customVoice
            embedding = resolvedEmbedding(cacheKey: custom.cacheKey, components: custom.components)
                ?? resolvedEmbedding(cacheKey: definition.identifier, components: definition.components)
            language = custom.isBritish ? .enGB : .enUS
            voiceBaseSpeed = hasPerVoiceOverride ? tuning.clampedSpeed : custom.clampedSpeed
            voiceDescriptor = "custom(\(custom.primarySpeaker)+\(custom.secondarySpeaker)@\(Int((custom.clampedRatio * 100).rounded()))%)"
        } else {
            embedding = resolvedEmbedding(cacheKey: definition.identifier, components: definition.components)
            language = definition.isBritish ? .enGB : .enUS
            voiceBaseSpeed = hasPerVoiceOverride ? tuning.clampedSpeed : definition.baseSpeed
            voiceDescriptor = definition.identifier
        }

        guard let resolvedEmb = embedding else {
            Self.logger.error("KokoroVoice: voice \(voiceDescriptor, privacy: .public) embedding missing in voices.npz")
            finishSynthesis(generation: gen)
            return
        }

        let effectiveSpeed = min(max(requestedSpeed * voiceBaseSpeed, 0.65), 1.40)

        let ssml = request.ssmlRepresentation
        var ssmlCursor = ssml.startIndex
        let chunkList = Self.chunks(for: text, tuning: tuning)
        var ttfaMs: Double?

        for chunk in chunkList {
            guard isCurrent(gen) else { return }
            synthesizeChunk(
                chunk,
                tuning: tuning,
                engine: engine,
                embedding: resolvedEmb,
                language: language,
                speed: effectiveSpeed,
                request: request,
                ssml: ssml,
                ssmlCursor: &ssmlCursor,
                generation: gen,
                depth: 0,
                requestT0: requestT0,
                ttfaMs: &ttfaMs
            )
        }

        guard isCurrent(gen) else { return }
        let wallSec = CFAbsoluteTimeGetCurrent() - requestT0
        let audioSec = Double(producerWritten) / Self.sampleRate
        let rtf = wallSec / max(audioSec, 0.001)
        let ttfaStr = ttfaMs.map { String(format: "%.0f", $0) } ?? "n/a"
        Self.logger.notice(
            "KokoroVoice: gen=\(gen, privacy: .public) profile=\(config.latencyProfile.rawValue, privacy: .public) preset=\(tuning.presetID, privacy: .public) cacheMB=\(tuning.clampedCacheMB, privacy: .public) voice=\(voiceDescriptor, privacy: .public) chunks=\(chunkList.count, privacy: .public) speed=\(String(format: "%.2f", effectiveSpeed), privacy: .public) TTFA=\(ttfaStr, privacy: .public)ms audio=\(String(format: "%.2f", audioSec), privacy: .public)s synth=\(String(format: "%.2f", wallSec), privacy: .public)s RTF=\(String(format: "%.3f", rtf), privacy: .public)"
        )
        finishSynthesis(generation: gen)
    }

    @discardableResult
    private func synthesizeChunk(_ chunk: SpeechChunk, tuning: VoiceTuningSettings,
                                 engine: KokoroTTS, embedding: MLXArray,
                                 language: KokoroSwift.Language, speed: Float,
                                 request: AVSpeechSynthesisProviderRequest, ssml: String,
                                 ssmlCursor: inout String.Index, generation gen: Int, depth: Int,
                                 requestT0: CFAbsoluteTime, ttfaMs: inout Double?) -> Int {
        guard isCurrent(gen) else { return 0 }
        do {
            let (rawAudio, tokens) = try engine.generateAudio(
                voice: embedding,
                language: language,
                text: chunk.text,
                speed: speed
            )
            // Abort immediately if cancelled during synthesis so no stale samples are written.
            guard isCurrent(gen) else { return 0 }

            let baseFrame = producerWritten
            let (written, leadingRemoved) = appendTrimmedAndPolished(
                rawAudio,
                leadingCap: Self.samples(forMilliseconds: tuning.leadingSilenceMs),
                trailingCap: chunk.trailingCapSamples,
                fadeSamples: Self.samples(forMilliseconds: tuning.seamFadeMs),
                softClipKnee: tuning.clampedKnee,
                generation: gen
            )
            if ttfaMs == nil && written > 0 {
                ttfaMs = (CFAbsoluteTimeGetCurrent() - requestT0) * 1000.0
            }
            if let tokens, isCurrent(gen) {
                emitWordMarkers(
                    tokens,
                    request: request,
                    ssml: ssml,
                    ssmlCursor: &ssmlCursor,
                    startFrame: baseFrame - leadingRemoved,
                    generation: gen
                )
            }
            return written
        } catch KokoroTTS.KokoroTTSError.tooManyTokens where depth < 6 {
            let pieces = Self.splitTooLong(chunk.text)
            let clauseCap = Self.samples(forMilliseconds: tuning.clauseTrailingMs)
            var produced = 0
            for (idx, piece) in pieces.enumerated() {
                guard isCurrent(gen) else { return produced }
                let trailing = (idx == pieces.count - 1) ? chunk.trailingCapSamples : clauseCap
                let subChunk = SpeechChunk(text: piece, trailingCapSamples: trailing)
                produced += synthesizeChunk(
                    subChunk,
                    tuning: tuning,
                    engine: engine,
                    embedding: embedding,
                    language: language,
                    speed: speed,
                    request: request,
                    ssml: ssml,
                    ssmlCursor: &ssmlCursor,
                    generation: gen,
                    depth: depth + 1,
                    requestT0: requestT0,
                    ttfaMs: &ttfaMs
                )
            }
            return produced
        } catch {
            Self.logger.error("KokoroVoice: synthesis failed for \(chunk.text.count, privacy: .public)-char chunk: \(String(describing: error), privacy: .public)")
            return 0
        }
    }

    // MARK: - Word highlighting

    private func emitWordMarkers(_ tokens: [MToken], request: AVSpeechSynthesisProviderRequest,
                                 ssml: String, ssmlCursor: inout String.Index,
                                 startFrame: Int, generation gen: Int) {
        guard let block = speechSynthesisOutputMetadataBlock, isCurrent(gen) else { return }
        var markers: [AVSpeechSynthesisMarker] = []
        markers.reserveCapacity(tokens.count)
        for token in tokens {
            guard let startTs = token.start_ts,
                  let range = Self.advanceSSMLRange(for: token.text, in: ssml, cursor: &ssmlCursor)
            else { continue }
            let frame = max(0, startFrame + Int(startTs * Self.sampleRate))
            let byteOffset = frame * MemoryLayout<Float>.size
            markers.append(AVSpeechSynthesisMarker(
                markerType: .word,
                forTextRange: range,
                atByteSampleOffset: byteOffset
            ))
        }
        if !markers.isEmpty { block(markers, request) }
    }

    private static func advanceSSMLRange(for tokenText: String, in ssml: String,
                                         cursor: inout String.Index) -> NSRange? {
        let needle = tokenText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty, cursor < ssml.endIndex,
              let found = ssml.range(of: needle, options: [.caseInsensitive],
                                     range: cursor..<ssml.endIndex)
        else { return nil }
        cursor = found.upperBound
        return NSRange(found, in: ssml)
    }

    public override func cancelSpeechRequest() {
        generation.wrappingAdd(1, ordering: .relaxed)
        availableCount.store(0, ordering: .releasing)
        producerDone.store(true, ordering: .releasing)
        cond.lock(); cond.broadcast(); cond.unlock()
    }

    // MARK: - Producer side & Zero-Copy In-Place Audio DSP (synthQueue)

    private func isCurrent(_ gen: Int) -> Bool {
        gen == generation.load(ordering: .acquiring)
    }

    private func raisedCosineRamp(length: Int) -> [Float] {
        if let cached = fadeTableCache[length] { return cached }
        var ramp = [Float](repeating: 1.0, count: length)
        let denom = Float(max(length - 1, 1))
        for i in 0..<length {
            ramp[i] = 0.5 * (1.0 - cosf(Float.pi * Float(i) / denom))
        }
        fadeTableCache[length] = ramp
        return ramp
    }

    /// Scans edge silence bounds, applies cached raised-cosine seam fades and fast `tanhf`
    /// soft-clipping in a single zero-copy pass directly into `audioBuffer + producerWritten`.
    private func appendTrimmedAndPolished(_ rawAudio: [Float], leadingCap: Int, trailingCap: Int,
                                          fadeSamples: Int, softClipKnee: Float,
                                          generation gen: Int) -> (written: Int, leadingRemoved: Int) {
        let n = rawAudio.count
        guard n > 0, isCurrent(gen) else { return (0, 0) }

        let threshold: Float = 0.01
        var start = 0
        var end = n - 1

        rawAudio.withUnsafeBufferPointer { src in
            guard let base = src.baseAddress else { return }
            var firstVoice = 0
            while firstVoice < n && abs(base[firstVoice]) < threshold { firstVoice += 1 }
            if firstVoice < n {
                var lastVoice = n - 1
                while lastVoice > firstVoice && abs(base[lastVoice]) < threshold { lastVoice -= 1 }
                start = max(0, firstVoice - leadingCap)
                end = min(n - 1, lastVoice + trailingCap)
            }
        }

        let trimmedLen = end - start + 1
        let availableSpace = Self.audioCapacity - producerWritten
        let count = min(trimmedLen, availableSpace)
        guard count > 0, isCurrent(gen) else { return (0, start) }

        let fade = min(fadeSamples, count / 2)
        let applyStartFade = (start > 0 && fade > 1)
        let applyEndFade = (end < n - 1 && fade > 1)
        let ramp: [Float] = (applyStartFade || applyEndFade) ? raisedCosineRamp(length: fade) : []

        let knee: Float = softClipKnee
        let headroom: Float = max(0.01, 1.0 - knee)
        let invHeadroom: Float = 1.0 / headroom
        let dst = audioBuffer + producerWritten

        rawAudio.withUnsafeBufferPointer { src in
            guard let base = src.baseAddress else { return }
            let srcStart = base + start
            for i in 0..<count {
                var s = srcStart[i]
                if applyStartFade && i < fade {
                    s *= ramp[i]
                }
                if applyEndFade && i >= count - fade {
                    s *= ramp[count - 1 - i]
                }
                let a = abs(s)
                if a > knee {
                    let sign: Float = s < 0 ? -1.0 : 1.0
                    s = sign * (knee + headroom * tanhf((a - knee) * invHeadroom))
                }
                dst[i] = s
            }
        }

        guard isCurrent(gen) else { return (0, start) }
        producerWritten += count
        availableCount.store(producerWritten, ordering: .releasing)
        cond.lock(); cond.signal(); cond.unlock()

        if count < trimmedLen {
            Self.logger.warning("KokoroVoice: playback buffer full at \(Self.audioCapacity / Int(Self.sampleRate), privacy: .public)s — truncating utterance")
        }
        return (count, start)
    }

    private func finishSynthesis(generation gen: Int) {
        guard gen == generation.load(ordering: .acquiring) else { return }
        producerDone.store(true, ordering: .releasing)
        cond.lock(); cond.broadcast(); cond.unlock()
    }

    // MARK: - Dual-budget text chunking (prosody-safe opening split)

    private static func chunks(for text: String, tuning: VoiceTuningSettings) -> [SpeechChunk] {
        let paragraphs = text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !paragraphs.isEmpty else { return [] }

        let clauseCap = samples(forMilliseconds: tuning.clauseTrailingMs)
        let sentenceCap = samples(forMilliseconds: tuning.sentenceTrailingMs)
        let paragraphCap = samples(forMilliseconds: tuning.paragraphTrailingMs)

        var result: [SpeechChunk] = []

        for (pIndex, paragraph) in paragraphs.enumerated() {
            let isLastParagraph = (pIndex == paragraphs.count - 1)
            let sentences = self.sentences(in: paragraph)
            guard !sentences.isEmpty else { continue }

            var paraChunks: [SpeechChunk] = []
            var buffer = ""
            func flush(trailing: Int = sentenceCap) {
                if !buffer.isEmpty {
                    paraChunks.append(SpeechChunk(text: buffer, trailingCapSamples: trailing))
                    buffer = ""
                }
            }

            for (sIndex, sentence) in sentences.enumerated() {
                if pIndex == 0 && sIndex == 0 {
                    // Opening sentence: split at early clause/phrase boundary if long for snappy TTFA.
                    if let (head, tail) = splitOpeningClauseIfNeeded(sentence, tuning: tuning) {
                        paraChunks.append(SpeechChunk(text: head, trailingCapSamples: clauseCap))
                        buffer = tail
                    } else {
                        paraChunks.append(SpeechChunk(text: sentence, trailingCapSamples: sentenceCap))
                    }
                } else if buffer.isEmpty {
                    buffer = sentence
                } else if buffer.count + 1 + sentence.count <= tuning.maxChunkChars {
                    buffer += " " + sentence
                } else {
                    flush(trailing: sentenceCap)
                    buffer = sentence
                }
            }
            flush(trailing: sentenceCap)

            if !isLastParagraph, let last = paraChunks.popLast() {
                paraChunks.append(SpeechChunk(text: last.text, trailingCapSamples: paragraphCap))
            }
            result.append(contentsOf: paraChunks)
        }

        return result
    }

    private static func splitOpeningClauseIfNeeded(_ sentence: String, tuning: VoiceTuningSettings) -> (String, String)? {
        guard sentence.count > tuning.firstChunkChars else { return nil }
        let chars = Array(sentence)
        let clauseBreaks: Set<Character> = [",", ";", ":", "—", "–"]
        let upper = min(tuning.firstChunkChars, chars.count - 1)
        let lower = tuning.firstClauseMinIndex
        guard lower < upper else { return nil }

        // 1. Prefer explicit clause punctuation within the opening window.
        for idx in lower...upper {
            if clauseBreaks.contains(chars[idx]) {
                let head = String(chars[0...idx]).trimmingCharacters(in: .whitespacesAndNewlines)
                let tail = String(chars[(idx + 1)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !head.isEmpty && !tail.isEmpty {
                    return (head, tail)
                }
            }
        }

        // 2. Prosody-safe natural breath/conjunction word boundary (split BEFORE the word).
        for idx in stride(from: upper, through: lower, by: -1) {
            if chars[idx] == " " {
                var wEnd = idx + 1
                while wEnd < chars.count && chars[wEnd].isLetter { wEnd += 1 }
                if wEnd > idx + 1 {
                    let word = String(chars[(idx + 1)..<wEnd]).lowercased()
                    if breathBoundaryWords.contains(word) {
                        let head = String(chars[0..<idx]).trimmingCharacters(in: .whitespacesAndNewlines)
                        let tail = String(chars[(idx + 1)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !head.isEmpty && !tail.isEmpty {
                            return (head, tail)
                        }
                    }
                }
            }
        }

        // 3. Space fallback for compact opening budgets or very long comma-less sentences.
        if tuning.firstChunkChars <= 60 || (tuning.firstChunkChars <= 100 && sentence.count > 120) {
            for idx in stride(from: upper, through: lower, by: -1) {
                if chars[idx] == " " {
                    let head = String(chars[0..<idx]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let tail = String(chars[(idx + 1)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !head.isEmpty && !tail.isEmpty {
                        return (head, tail)
                    }
                }
            }
        }
        return nil
    }

    private static func sentences(in text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var result: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let sentence = text[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if !sentence.isEmpty { result.append(sentence) }
            return true
        }
        return result.isEmpty ? [text] : result
    }

    private static func splitTooLong(_ text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = Array(trimmed)
        guard chars.count > 1 else { return [trimmed] }
        let middle = chars.count / 2

        let clausePunctuation: Set<Character> = [";", ":", ",", "—", "–", ")", "("]
        func nearestBreak(where matches: (Character) -> Bool) -> Int? {
            for radius in 0..<chars.count {
                for candidate in [middle - radius, middle + radius]
                where candidate > 0 && candidate < chars.count - 1 {
                    if matches(chars[candidate]) { return candidate + 1 }
                }
            }
            return nil
        }

        let cut = nearestBreak { clausePunctuation.contains($0) }
            ?? nearestBreak { $0 == " " }
            ?? middle

        let first = String(chars[0..<cut]).trimmingCharacters(in: .whitespacesAndNewlines)
        let second = String(chars[cut...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return [first, second].filter { !$0.isEmpty }
    }

    // MARK: - Rendering (consumer side)

    public override var internalRenderBlock: AUInternalRenderBlock {
        return { [weak self] actionFlags, _, frameCount, _, outputAudioBufferList, _, _ in
            let output = UnsafeMutableAudioBufferListPointer(outputAudioBufferList)[0]
            let frames = output.mData!.assumingMemoryBound(to: Float32.self)
            let frameCountInt = Int(frameCount)

            guard let self else {
                for i in 0..<frameCountInt { frames[i] = 0 }
                actionFlags.pointee = .offlineUnitRenderAction_Complete
                return noErr
            }

            let gen = self.generation.load(ordering: .acquiring)
            if gen != self.renderGen {
                self.renderGen = gen
                self.renderCursor = 0
            }

            var filled = 0
            while filled < frameCountInt {
                let avail = self.availableCount.load(ordering: .acquiring)
                let ready = avail - self.renderCursor
                if ready > 0 {
                    // HOT PATH — lock-free, allocation-free, ARC-free copy.
                    let take = min(ready, frameCountInt - filled)
                    (frames + filled).update(from: self.audioBuffer + self.renderCursor, count: take)
                    filled += take
                    self.renderCursor += take
                    continue
                }
                if self.producerDone.load(ordering: .acquiring) {
                    for i in filled..<frameCountInt { frames[i] = 0 }
                    actionFlags.pointee = .offlineUnitRenderAction_Complete
                    return noErr
                }
                // COLD PATH — wait for initial samples or producer completion.
                self.cond.lock()
                while self.generation.load(ordering: .acquiring) == gen,
                      self.availableCount.load(ordering: .acquiring) - self.renderCursor <= 0,
                      !self.producerDone.load(ordering: .acquiring) {
                    self.cond.wait()
                }
                self.cond.unlock()
                if self.generation.load(ordering: .acquiring) != gen {
                    for i in filled..<frameCountInt { frames[i] = 0 }
                    return noErr
                }
            }
            return noErr
        }
    }
}
