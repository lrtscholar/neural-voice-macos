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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerSection
                statusSection
                latencyProfileSection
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
                    Text("v2.0 · Native Mac")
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
