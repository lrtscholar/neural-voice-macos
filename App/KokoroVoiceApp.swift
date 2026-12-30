//
//  KokoroVoiceApp.swift
//  KokoroVoice v2.0 (Native Mac Edition)
//
//  Host application + native macOS MenuBarExtra for instant Latency Profile
//  switching, Custom Voice selection, and Speak Clipboard.
//

import SwiftUI

@main
struct KokoroVoiceApp: App {
    @StateObject private var appState = KokoroAppState()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("Kokoro Voice", id: "main") {
            ContentView(state: appState)
                .frame(minWidth: 660, minHeight: 720)
        }

        MenuBarExtra("Kokoro Voice", systemImage: "waveform.circle.fill") {
            MenuBarContentView(state: appState) {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarContentView: View {
    @ObservedObject var state: KokoroAppState
    let onOpenMainWindow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Kokoro Voice", systemImage: "waveform")
                    .font(.headline)
                Spacer()
                Text("v2.0 MLX")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }

            // 1-Click Latency Profile Switcher
            VStack(alignment: .leading, spacing: 6) {
                Text("Latency Profile")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(LatencyProfile.allCases) { profile in
                        Button {
                            state.setLatencyProfile(profile)
                        } label: {
                            Text(profile.displayName)
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(state.config.latencyProfile == profile ? Color.accentColor : Color.secondary.opacity(0.14))
                                .foregroundStyle(state.config.latencyProfile == profile ? .white : .primary)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Active Voice Selector
            VStack(alignment: .leading, spacing: 6) {
                Text("Active Voice (\(state.kokoroVoices.count) registered)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("Voice", selection: Binding(
                    get: { state.selectedVoiceIdentifier },
                    set: { state.selectVoice(identifier: $0) }
                )) {
                    ForEach(state.kokoroVoices, id: \.identifier) { voice in
                        Text(voice.name).tag(voice.identifier)
                    }
                }
                .labelsHidden()
                .disabled(state.kokoroVoices.isEmpty)

                if state.selectedVoiceIdentifier.hasSuffix(KokoroAppState.customVoiceSuffix) {
                    Text("Blend: \(state.config.customVoice.summaryText)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            // Quick Actions
            HStack(spacing: 8) {
                Button {
                    state.speakClipboard()
                } label: {
                    Label("Speak Clipboard", systemImage: "doc.on.clipboard")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(state.kokoroVoices.isEmpty)

                Button {
                    state.stopSpeaking()
                } label: {
                    Image(systemName: "stop.fill")
                }
                .buttonStyle(.bordered)
                .help("Stop Speaking")
            }

            // Last Telemetry Readout
            if let ttfa = state.lastTTFAMs, let rtf = state.lastRTF {
                HStack {
                    Text(String(format: "Last: %.0f ms TTFA · %.3f RTF", ttfa, rtf))
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }

            Divider()

            HStack {
                Button("Open Kokoro Voice…") {
                    onOpenMainWindow()
                }
                Spacer()
                Button("Spoken Content…") {
                    state.openSpokenContentSettings()
                }
            }
            .buttonStyle(.link)
            .font(.caption)

            HStack {
                Button("Refresh Voices") {
                    state.reloadVoices()
                }
                .buttonStyle(.link)
                .font(.caption)
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
        .padding(14)
        .frame(width: 300)
    }
}
