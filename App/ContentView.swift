//
//  ContentView.swift
//  KokoroVoice v2.0 (Native Mac Edition)
//
//  100% offline Apple Silicon SwiftUI interface:
//   - 3 live-synced Latency & Efficiency Profiles (Ultra-Low / Balanced / Studio)
//   - Live Custom Voice Blender across all 28 speakers in voices.npz (Kokoro Custom)
//   - Live voice preview, clipboard read-aloud, and real AVSpeechSynthesizer.write benchmark
//

import AVFoundation
import SwiftUI

struct ContentView: View {
    @ObservedObject var state: KokoroAppState

    @State private var lexTerm: String = ""
    @State private var lexSpoken: String = ""
    @State private var showNormalizedPreview = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerSection
                statusSection
                latencyProfileSection
                perVoiceSettingsSection
                accuracyAndPronunciationSection
                customVoiceBlenderSection
                previewAndBenchmarkSection
                systemVoiceSection
            }
            .padding(22)
        }
        .onAppear {
            state.reloadVoices()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Kokoro Voice")
                        .font(.largeTitle.bold())
                    Text("v2.2 · Native Mac")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Text("100% Offline Apple Silicon MLX System Voice · Zero Network")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                state.reloadVoices()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
    }

    // MARK: - Status

    private var statusSection: some View {
        GroupBox("System Voice Status") {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: state.kokoroVoices.isEmpty ? "xmark.circle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(state.kokoroVoices.isEmpty ? .red : .green)
                    Text(state.kokoroVoices.isEmpty
                         ? "No Kokoro voices registered yet. Click Refresh."
                         : "\(state.kokoroVoices.count) Kokoro MLX voices active in macOS (including live Kokoro Custom).")
                    Spacer()
                }
                HStack {
                    Image(systemName: "doc.badge.gearshape")
                        .foregroundStyle(.secondary)
                    Text("Live IPC: \(KokoroConfigStore.configFileURL.path)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
                if !state.statusNote.isEmpty {
                    Text(state.statusNote)
                        .font(.caption)
                        .foregroundStyle(.tint)
                }
            }
            .padding(4)
        }
    }

    // MARK: - Latency & Efficiency Profiles

    private var latencyProfileSection: some View {
        GroupBox("Apple Silicon Efficiency & Latency Profile (Live-Synced)") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    ForEach(LatencyProfile.allCases) { profile in
                        let selected = state.config.latencyProfile == profile
                        Button {
                            state.setLatencyProfile(profile)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Image(systemName: profile.symbolName)
                                    Text(profile.displayName)
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Text("≤\(profile.targetTtfaMs)ms")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(selected ? .white.opacity(0.9) : .secondary)
                                }
                                Text(profile.tagline)
                                    .font(.caption2)
                                    .foregroundStyle(selected ? .white.opacity(0.88) : .secondary)
                                    .lineLimit(1)
                                Text("Clause \(profile.firstChunkChars)c · Chunk \(profile.maxChunkChars)c · Cache \(profile.mlxCacheLimitMB)MB")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(selected ? .white.opacity(0.82) : .secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(selected ? Color.accentColor : Color.secondary.opacity(0.10))
                            .foregroundStyle(selected ? .white : .primary)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }

                let p = state.config.latencyProfile
                Text("Active: \(p.displayName) · Lead silence \(Int(p.leadingSilenceMs)) ms · Sentence pause \(Int(p.sentenceTrailingMs)) ms · Paragraph pause \(Int(p.paragraphTrailingMs)) ms · Seam fade \(Int(p.seamFadeMs)) ms")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(4)
        }
    }

    // MARK: - Per-Voice Presets & Advanced Settings (v2.2)

    private var perVoiceSettingsSection: some View {
        let tuning = state.activeVoiceTuning
        let hasOverride = state.config.voiceSettings[state.activeVoiceSuffix] != nil
        return GroupBox("Per-Voice Presets & Advanced Settings (\(state.selectedVoice?.name ?? state.activeVoiceSuffix))") {
            VStack(alignment: .leading, spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(VoicePresetDefinition.all) { preset in
                            let isActive = hasOverride && tuning.presetID == preset.id
                            Button {
                                state.applyPresetToSelectedVoice(preset)
                            } label: {
                                Text(preset.name)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(isActive ? Color.accentColor : Color.secondary.opacity(0.12))
                                    .foregroundStyle(isActive ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help(preset.summary)
                        }
                        if hasOverride {
                            Button("Inherit Global") {
                                state.resetSelectedVoiceTuning()
                            }
                            .font(.caption)
                        }
                    }
                }

                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Base Speed: \(String(format: "%.2f×", tuning.clampedSpeed))")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Slider(value: Binding(
                            get: { Double(tuning.clampedSpeed) },
                            set: { val in state.updateSelectedVoiceTuning { $0.baseSpeed = Float(val) } }
                        ), in: 0.75...1.35, step: 0.01)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Opening Chunk: \(tuning.firstChunkChars) chars")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Slider(value: Binding(
                            get: { Double(tuning.firstChunkChars) },
                            set: { val in state.updateSelectedVoiceTuning { $0.firstChunkChars = Int(val) } }
                        ), in: 35...220, step: 5)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Max Chunk: \(tuning.maxChunkChars) chars")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Slider(value: Binding(
                            get: { Double(tuning.maxChunkChars) },
                            set: { val in state.updateSelectedVoiceTuning { $0.maxChunkChars = Int(val) } }
                        ), in: 100...460, step: 10)
                    }
                }

                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sentence Pause: \(Int(tuning.sentenceTrailingMs)) ms")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Slider(value: Binding(
                            get: { tuning.sentenceTrailingMs },
                            set: { val in state.updateSelectedVoiceTuning { $0.sentenceTrailingMs = val } }
                        ), in: 80...520, step: 10)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Seam Fade: \(Int(tuning.seamFadeMs)) ms")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Slider(value: Binding(
                            get: { tuning.seamFadeMs },
                            set: { val in state.updateSelectedVoiceTuning { $0.seamFadeMs = val } }
                        ), in: 0...20, step: 1)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Metal Cache: \(tuning.clampedCacheMB) MB")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Slider(value: Binding(
                            get: { Double(tuning.clampedCacheMB) },
                            set: { val in state.updateSelectedVoiceTuning { $0.mlxCacheLimitMB = Int(val) } }
                        ), in: 64...512, step: 64)
                    }
                }

                Text(hasOverride
                     ? "Per-voice override active for \(state.activeVoiceSuffix) (preset: \(tuning.presetID)). Saved independently per voice."
                     : "Inheriting global \(state.config.latencyProfile.displayName) profile. Click a preset or drag any slider to customize this voice.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(4)
        }
    }

    // MARK: - Accuracy & Pronunciation Lexicon (v2.2)

    private var accuracyAndPronunciationSection: some View {
        GroupBox("Speech Accuracy & Pronunciation Dictionary (Live)") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    Toggle("Units (kHz/GB/ms)", isOn: Binding(
                        get: { state.config.accuracy.expandUnits },
                        set: { v in state.updateAccuracy { $0.expandUnits = v } }
                    ))
                    Toggle("Currency ($19.99)", isOn: Binding(
                        get: { state.config.accuracy.expandCurrency },
                        set: { v in state.updateAccuracy { $0.expandCurrency = v } }
                    ))
                    Toggle("Versions (v2.2.0)", isOn: Binding(
                        get: { state.config.accuracy.expandVersions },
                        set: { v in state.updateAccuracy { $0.expandVersions = v } }
                    ))
                    Toggle("Acronyms (VRAM/MLX)", isOn: Binding(
                        get: { state.config.accuracy.expandAcronyms },
                        set: { v in state.updateAccuracy { $0.expandAcronyms = v } }
                    ))
                }
                .font(.caption)

                HStack(spacing: 14) {
                    Toggle("Split snake_case / camelCase", isOn: Binding(
                        get: { state.config.accuracy.splitCodeIdentifiers },
                        set: { v in state.updateAccuracy { $0.splitCodeIdentifiers = v } }
                    ))
                    Toggle("Simplify URLs", isOn: Binding(
                        get: { state.config.accuracy.normalizeURLs },
                        set: { v in state.updateAccuracy { $0.normalizeURLs = v } }
                    ))
                    Spacer()
                    Button(showNormalizedPreview ? "Hide Preview" : "Preview Spoken Text") {
                        showNormalizedPreview.toggle()
                    }
                    .font(.caption)
                }
                .font(.caption)

                HStack(spacing: 8) {
                    TextField("Term (e.g. CUDA)", text: $lexTerm)
                        .textFieldStyle(.roundedBorder)
                    TextField("Spoken (e.g. Coo-da)", text: $lexSpoken)
                        .textFieldStyle(.roundedBorder)
                    Button("Add") {
                        state.setPronunciationOverride(term: lexTerm, spoken: lexSpoken)
                        lexTerm = ""
                        lexSpoken = ""
                    }
                    .disabled(lexTerm.trimmingCharacters(in: .whitespaces).isEmpty || lexSpoken.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                let keys = state.config.accuracy.pronunciationOverrides.keys.sorted()
                if !keys.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(keys, id: \.self) { term in
                                let spoken = state.config.accuracy.pronunciationOverrides[term] ?? ""
                                Button {
                                    state.removePronunciationOverride(term: term)
                                } label: {
                                    Text("\(term) → \(spoken) ×")
                                        .font(.caption2.monospaced())
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.secondary.opacity(0.14))
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .help("Click to remove override")
                            }
                        }
                    }
                }

                if showNormalizedPreview {
                    Text(state.normalizedPreviewText())
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(4)
        }
    }

    // MARK: - Live Custom Voice Blender (All 28 Speakers)

    private var customVoiceBlenderSection: some View {
        GroupBox("Kokoro Custom — Live 28-Speaker Voice Blender") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Primary Speaker")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Picker("Primary", selection: Binding(
                            get: { state.config.customVoice.primarySpeaker },
                            set: { val in
                                state.updateCustomVoice { cfg in
                                    cfg.primarySpeaker = val
                                    if let sp = KokoroSpeaker.find(val) {
                                        cfg.language = sp.accent
                                    }
                                }
                            }
                        )) {
                            ForEach(KokoroSpeaker.all) { speaker in
                                Text(speaker.name).tag(speaker.id)
                            }
                        }
                        .labelsHidden()
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Secondary Speaker")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Picker("Secondary", selection: Binding(
                            get: { state.config.customVoice.secondarySpeaker },
                            set: { val in state.updateCustomVoice { $0.secondarySpeaker = val } }
                        )) {
                            ForEach(KokoroSpeaker.all) { speaker in
                                Text(speaker.name).tag(speaker.id)
                            }
                        }
                        .labelsHidden()
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Accent / G2P")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Picker("Accent", selection: Binding(
                            get: { state.config.customVoice.language },
                            set: { val in state.updateCustomVoice { $0.language = val } }
                        )) {
                            Text("US (en-US)").tag("en-US")
                            Text("UK (en-GB)").tag("en-GB")
                        }
                        .labelsHidden()
                        .frame(width: 112)
                    }
                }

                // Blend Ratio Slider (0% - 100% secondary)
                HStack {
                    let secPct = Int((state.config.customVoice.clampedRatio * 100.0).rounded())
                    let priPct = 100 - secPct
                    Text("Blend")
                        .frame(width: 56, alignment: .leading)
                    Slider(
                        value: Binding(
                            get: { Double(state.config.customVoice.secondaryRatio) },
                            set: { val in state.updateCustomVoice { $0.secondaryRatio = Float(val) } }
                        ),
                        in: 0.0...1.0,
                        step: 0.05
                    )
                    Text("\(priPct)% / \(secPct)%")
                        .monospacedDigit()
                        .frame(width: 78, alignment: .trailing)
                }

                // Custom Base Speed Slider (0.75x - 1.35x)
                HStack {
                    Text("Base Pace")
                        .frame(width: 56, alignment: .leading)
                    Slider(
                        value: Binding(
                            get: { Double(state.config.customVoice.baseSpeed) },
                            set: { val in state.updateCustomVoice { $0.baseSpeed = Float(val) } }
                        ),
                        in: 0.75...1.35,
                        step: 0.02
                    )
                    Text(String(format: "%.2f×", state.config.customVoice.clampedSpeed))
                        .monospacedDigit()
                        .frame(width: 78, alignment: .trailing)
                }

                HStack {
                    Text(state.config.customVoice.summaryText)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Preview Kokoro Custom") {
                        state.speakCustomPreview()
                    }
                    .disabled(state.customVoice == nil)
                }
            }
            .padding(4)
        }
    }

    // MARK: - Preview & Benchmark

    private var previewAndBenchmarkSection: some View {
        GroupBox("Test & Live Latency Benchmark") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("System Voice", selection: Binding(
                    get: { state.selectedVoiceIdentifier },
                    set: { state.selectVoice(identifier: $0) }
                )) {
                    ForEach(state.kokoroVoices, id: \.identifier) { voice in
                        Text(voice.name).tag(voice.identifier)
                    }
                }
                .disabled(state.kokoroVoices.isEmpty)

                HStack {
                    Text("Rate")
                        .frame(width: 44, alignment: .leading)
                    Slider(value: $state.previewRateMultiplier, in: 0.75...1.35, step: 0.05)
                    Text(String(format: "%.2f×", state.previewRateMultiplier))
                        .monospacedDigit()
                        .frame(width: 52, alignment: .trailing)
                }

                TextEditor(text: $state.sampleText)
                    .font(.body)
                    .frame(height: 76)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.quaternary))

                HStack {
                    Button("Speak") {
                        state.speak()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(state.kokoroVoices.isEmpty)

                    Button("Speak Clipboard") {
                        state.speakClipboard()
                    }
                    .disabled(state.kokoroVoices.isEmpty)

                    Button("Stop") {
                        state.stopSpeaking()
                    }

                    Button("Benchmark Latency") {
                        state.runBenchmark()
                    }
                    .disabled(state.kokoroVoices.isEmpty || state.isBenchmarking)

                    Spacer()
                }

                if !state.lastBenchmarkSummary.isEmpty {
                    Text(state.lastBenchmarkSummary)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(4)
        }
    }

    // MARK: - System Settings Helper

    private var systemVoiceSection: some View {
        GroupBox("Set as macOS System Voice") {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("System Settings → Accessibility → Spoken Content → System voice → Kokoro Heart Natural (or Kokoro Custom)")
                        .font(.caption)
                    Text("Any change to Latency Profile or Kokoro Custom applies immediately across Spoken Content, VoiceOver, and `say`.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Open Spoken Content") {
                    state.openSpokenContentSettings()
                }
            }
            .padding(4)
        }
    }
}
