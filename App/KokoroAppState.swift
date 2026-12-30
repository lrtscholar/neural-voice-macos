//
//  KokoroAppState.swift
//  KokoroVoice v2.0 (Native Mac Edition)
//
//  Observable state shared between the Main Window and the native macOS
//  MenuBarExtra: manages live config.json IPC, speech preview, clipboard
//  read-aloud, and real AVSpeechSynthesizer.write latency benchmarks.
//

import AppKit
import AVFoundation
import SwiftUI

@MainActor
final class KokoroAppState: NSObject, ObservableObject {
    static let identifierPrefix = "com.vicnaum.kokorovoice."
    static let defaultVoiceSuffix = ".heart_natural"
    static let customVoiceSuffix = ".custom"

    @Published var config: KokoroConfig = KokoroConfigStore.shared.current()
    @Published var kokoroVoices: [AVSpeechSynthesisVoice] = []
    @Published var selectedVoiceIdentifier: String = ""
    @Published var previewRateMultiplier: Double = 1.0
    @Published var sampleText: String = "Hello! I am Kokoro running natively on Apple Silicon. Because the opening clause streams early, playback begins immediately with lifelike studio phrasing."
    @Published var isSpeaking = false
    @Published var isBenchmarking = false
    @Published var lastBenchmarkSummary: String = ""
    @Published var lastTTFAMs: Double?
    @Published var lastRTF: Double?
    @Published var lastPeak: Float?
    @Published var lastSampleRate: Double?
    @Published var statusNote: String = ""

    private let synthesizer = AVSpeechSynthesizer()
    private var activeBenchmarkUtterance: AVSpeechUtterance?

    override init() {
        super.init()
        synthesizer.delegate = self
        // Ensure config.json exists on disk right away so the AudioUnit
        // extension always has a valid live-IPC file to watch.
        _ = KokoroConfigStore.shared.save(config)
        // Notify macOS VoiceDB (axassetsd) to refresh embedded extension voices
        // whenever the host app launches or upgrades from v1.4 -> v2.0.
        AVSpeechSynthesisProviderVoice.updateSpeechVoices()
        reloadVoices()
    }

    var selectedVoice: AVSpeechSynthesisVoice? {
        kokoroVoices.first { $0.identifier == selectedVoiceIdentifier }
    }

    var customVoice: AVSpeechSynthesisVoice? {
        kokoroVoices.first { $0.identifier.hasSuffix(Self.customVoiceSuffix) }
    }

    func reloadVoices() {
        AVSpeechSynthesisProviderVoice.updateSpeechVoices()
        let voices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.identifier.hasPrefix(Self.identifierPrefix) }
            .sorted { lhs, rhs in
                // Keep Heart Natural first and Custom near the top for convenience.
                if lhs.identifier.hasSuffix(Self.defaultVoiceSuffix) { return true }
                if rhs.identifier.hasSuffix(Self.defaultVoiceSuffix) { return false }
                if lhs.identifier.hasSuffix(Self.customVoiceSuffix) { return true }
                if rhs.identifier.hasSuffix(Self.customVoiceSuffix) { return false }
                return lhs.name < rhs.name
            }
        kokoroVoices = voices

        if selectedVoiceIdentifier.isEmpty || !voices.contains(where: { $0.identifier == selectedVoiceIdentifier }) {
            let preferredSuffix = ".\(config.selectedVoiceSuffix)"
            selectedVoiceIdentifier = voices.first(where: { $0.identifier.hasSuffix(preferredSuffix) })?.identifier
                ?? voices.first(where: { $0.identifier.hasSuffix(Self.defaultVoiceSuffix) })?.identifier
                ?? voices.first?.identifier
                ?? ""
        }
    }

    func setLatencyProfile(_ profile: LatencyProfile) {
        guard config.latencyProfile != profile else { return }
        config.latencyProfile = profile
        persistConfig(note: "Switched live profile to \(profile.displayName)")
    }

    func updateCustomVoice(_ transform: (inout CustomVoiceConfig) -> Void) {
        var updated = config.customVoice
        transform(&updated)
        guard updated != config.customVoice else { return }
        config.customVoice = updated
        persistConfig(note: "Updated Kokoro Custom live blend")
    }

    var activeVoiceSuffix: String {
        selectedVoiceIdentifier.split(separator: ".").last.map(String.init) ?? config.selectedVoiceSuffix
    }

    var activeVoiceTuning: VoiceTuningSettings {
        let suffix = activeVoiceSuffix
        let fallbackSpeed: Float = suffix == "custom" ? config.customVoice.clampedSpeed : 0.98
        return config.effectiveTuning(forVoiceSuffix: suffix, fallbackBaseSpeed: fallbackSpeed)
    }

    func applyPresetToSelectedVoice(_ preset: VoicePresetDefinition) {
        let suffix = activeVoiceSuffix
        config.voiceSettings[suffix] = preset.settings
        persistConfig(note: "Applied '\(preset.name)' preset to \(selectedVoice?.name ?? suffix)")
    }

    func updateSelectedVoiceTuning(_ transform: (inout VoiceTuningSettings) -> Void) {
        let suffix = activeVoiceSuffix
        var current = activeVoiceTuning
        transform(&current)
        current.presetID = "custom"
        config.voiceSettings[suffix] = current
        persistConfig(note: "Saved custom settings for \(selectedVoice?.name ?? suffix)")
    }

    func resetSelectedVoiceTuning() {
        let suffix = activeVoiceSuffix
        config.voiceSettings.removeValue(forKey: suffix)
        persistConfig(note: "Reset \(selectedVoice?.name ?? suffix) to inherit global \(config.latencyProfile.displayName) profile")
    }

    func updateAccuracy(_ transform: (inout AccuracySettings) -> Void) {
        var acc = config.accuracy
        transform(&acc)
        guard acc != config.accuracy else { return }
        config.accuracy = acc
        persistConfig(note: "Updated accuracy & pronunciation rules")
    }

    func setPronunciationOverride(term: String, spoken: String) {
        let cleanTerm = term.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSpoken = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTerm.isEmpty, !cleanSpoken.isEmpty else { return }
        config.accuracy.pronunciationOverrides[cleanTerm] = cleanSpoken
        persistConfig(note: "Saved pronunciation: \(cleanTerm) → \(cleanSpoken)")
    }

    func removePronunciationOverride(term: String) {
        config.accuracy.pronunciationOverrides.removeValue(forKey: term)
        persistConfig(note: "Removed pronunciation override: \(term)")
    }

    func normalizedPreviewText(for text: String? = nil) -> String {
        SSML.plainText(from: text ?? sampleText, accuracy: config.accuracy)
    }

    func selectVoice(identifier: String) {
        selectedVoiceIdentifier = identifier
        if let suffix = identifier.split(separator: ".").last {
            config.selectedVoiceSuffix = String(suffix)
            persistConfig(note: nil)
        }
    }

    private func persistConfig(note: String?) {
        let ok = KokoroConfigStore.shared.save(config)
        if let note {
            statusNote = ok ? note : "Failed to save config.json"
        }
    }

    func speak(_ text: String? = nil, voice overrideVoice: AVSpeechSynthesisVoice? = nil) {
        let content = (text ?? sampleText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        guard let voice = overrideVoice ?? selectedVoice else {
            statusNote = "No Kokoro voice registered yet — click Refresh."
            return
        }
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: content)
        utterance.voice = voice
        utterance.rate = Self.mappedRate(multiplier: previewRateMultiplier)
        isSpeaking = true
        statusNote = "Speaking with \(voice.name) (\(config.latencyProfile.displayName))…"
        synthesizer.speak(utterance)
    }

    func speakCustomPreview() {
        guard let custom = customVoice else {
            statusNote = "Kokoro Custom voice not registered yet — click Refresh."
            return
        }
        selectVoice(identifier: custom.identifier)
        speak(
            "Hello! This is Kokoro Custom blending \(config.customVoice.primarySpeaker) and \(config.customVoice.secondarySpeaker) live on Apple Silicon.",
            voice: custom
        )
    }

    func speakClipboard() {
        guard let clip = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !clip.isEmpty else {
            statusNote = "Clipboard has no text to speak."
            return
        }
        speak(clip)
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
        statusNote = "Stopped."
    }

    func runBenchmark(voice overrideVoice: AVSpeechSynthesisVoice? = nil) {
        guard !isBenchmarking, let voice = overrideVoice ?? selectedVoice else { return }
        isBenchmarking = true
        let profile = config.latencyProfile
        lastBenchmarkSummary = "Benchmarking \(voice.name) (\(profile.displayName))…"

        let benchText = "Kokoro is running locally on Apple Silicon with tuned studio voices. Because the opening clause streams early, playback starts quickly while keeping natural human phrasing."
        let utterance = AVSpeechUtterance(string: benchText)
        utterance.voice = voice
        utterance.rate = Self.mappedRate(multiplier: previewRateMultiplier)
        activeBenchmarkUtterance = utterance

        let start = CFAbsoluteTimeGetCurrent()
        var firstAudioTime: CFAbsoluteTime?
        var totalFrames: AVAudioFrameCount = 0
        var sampleRate: Double = 24_000
        var peak: Float = 0

        synthesizer.write(utterance) { [weak self] buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            let frames = pcm.frameLength
            if frames > 0 {
                if firstAudioTime == nil {
                    firstAudioTime = CFAbsoluteTimeGetCurrent()
                }
                sampleRate = pcm.format.sampleRate
                totalFrames += frames
                if let ch = pcm.floatChannelData?[0] {
                    for i in 0..<Int(frames) {
                        let a = abs(ch[i])
                        if a > peak { peak = a }
                    }
                }
            } else {
                let wall = CFAbsoluteTimeGetCurrent() - start
                let ttfaMs = ((firstAudioTime ?? CFAbsoluteTimeGetCurrent()) - start) * 1000.0
                let duration = Double(totalFrames) / max(sampleRate, 1)
                let rtf = wall / max(duration, 0.001)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isBenchmarking = false
                    self.activeBenchmarkUtterance = nil
                    self.lastTTFAMs = ttfaMs
                    self.lastRTF = rtf
                    self.lastPeak = peak
                    self.lastSampleRate = sampleRate
                    self.lastBenchmarkSummary = String(
                        format: "[%@] TTFA: %.0f ms · Audio: %.2f s · RTF: %.3f · Peak: %.2f · %.0f Hz",
                        profile.displayName, ttfaMs, duration, rtf, peak, sampleRate
                    )
                }
            }
        }
    }

    func openSpokenContentSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?TextToSpeech") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func mappedRate(multiplier: Double) -> Float {
        let base = Double(AVSpeechUtteranceDefaultSpeechRate)
        let scaled = Float(base * multiplier)
        return min(max(scaled, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
    }
}

extension KokoroAppState: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if utterance !== self.activeBenchmarkUtterance {
                self.isSpeaking = false
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.isSpeaking = false
        }
    }
}
