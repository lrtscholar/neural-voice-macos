//
//  KokoroConfig.swift
//  KokoroVoice v2.0 (Shared between Host App, Menu Bar, & AudioUnit Extension)
//
//  Live IPC configuration stored at:
//    ~/Library/Application Support/KokoroVoice/config.json
//
//  Uses POSIX `getpwuid(getuid())` so both the sandboxed Host App and the
//  sandboxed AudioUnit Extension resolve the exact same real-home path
//  (rather than per-target container paths), combined with atomic writes
//  and modification-time caching on every synthesis request.
//

import Darwin
import Foundation

// MARK: - Native Apple Silicon Efficiency & Latency Profiles

public enum LatencyProfile: String, CaseIterable, Identifiable, Codable, Sendable {
    case ultraLow = "ultra-low"
    case balanced = "balanced"
    case studio = "studio"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ultraLow: return "Ultra-Low"
        case .balanced: return "Balanced"
        case .studio: return "Studio"
        }
    }

    public var tagline: String {
        switch self {
        case .ultraLow: return "Instant / VoiceOver / Low-RAM"
        case .balanced: return "Daily Default (Recommended)"
        case .studio: return "Books & Long-Form Narration"
        }
    }

    public var symbolName: String {
        switch self {
        case .ultraLow: return "bolt.fill"
        case .balanced: return "waveform"
        case .studio: return "books.vertical.fill"
        }
    }

    /// Opening sentence clause-split threshold (characters).
    public var firstChunkChars: Int {
        switch self {
        case .ultraLow: return 48
        case .balanced: return 90
        case .studio: return 180
        }
    }

    /// Minimum character offset before splitting an opening clause.
    public var firstClauseMinIndex: Int {
        switch self {
        case .ultraLow: return 20
        case .balanced: return 35
        case .studio: return 60
        }
    }

    /// Follow-on packed sentence chunk budget (characters), safely below Kokoro's 510-token cap.
    public var maxChunkChars: Int {
        switch self {
        case .ultraLow: return 160
        case .balanced: return 280
        case .studio: return 420
        }
    }

    /// Edge silence & seam fade caps (milliseconds).
    public var leadingSilenceMs: Double {
        switch self {
        case .ultraLow: return 10
        case .balanced: return 20
        case .studio: return 35
        }
    }

    public var clauseTrailingMs: Double {
        switch self {
        case .ultraLow: return 70
        case .balanced: return 110
        case .studio: return 160
        }
    }

    public var sentenceTrailingMs: Double {
        switch self {
        case .ultraLow: return 150
        case .balanced: return 240
        case .studio: return 300
        }
    }

    public var paragraphTrailingMs: Double {
        switch self {
        case .ultraLow: return 280
        case .balanced: return 420
        case .studio: return 520
        }
    }

    public var seamFadeMs: Double {
        switch self {
        case .ultraLow: return 6
        case .balanced: return 8
        case .studio: return 12
        }
    }

    /// MLX Metal buffer cache limit in megabytes for memory-efficiency tuning.
    public var mlxCacheLimitMB: Int {
        switch self {
        case .ultraLow: return 64
        case .balanced: return 256
        case .studio: return 512
        }
    }

    public var targetTtfaMs: Int {
        switch self {
        case .ultraLow: return 120
        case .balanced: return 200
        case .studio: return 450
        }
    }
}

// MARK: - All 28 Kokoro Speakers in voices.npz

public struct KokoroSpeaker: Identifiable, Hashable, Sendable {
    public let id: String        // e.g. "af_heart"
    public let name: String      // e.g. "Heart (US Female)"
    public let accent: String    // "en-US" or "en-GB"
    public let isFemale: Bool

    public var npzKey: String { "\(id).npy" }

    public static let all: [KokoroSpeaker] = [
        // US English — Female (11)
        KokoroSpeaker(id: "af_heart",   name: "Heart (US · F)",   accent: "en-US", isFemale: true),
        KokoroSpeaker(id: "af_bella",   name: "Bella (US · F)",   accent: "en-US", isFemale: true),
        KokoroSpeaker(id: "af_nicole",  name: "Nicole (US · F)",  accent: "en-US", isFemale: true),
        KokoroSpeaker(id: "af_aoede",   name: "Aoede (US · F)",   accent: "en-US", isFemale: true),
        KokoroSpeaker(id: "af_kore",    name: "Kore (US · F)",    accent: "en-US", isFemale: true),
        KokoroSpeaker(id: "af_sarah",   name: "Sarah (US · F)",   accent: "en-US", isFemale: true),
        KokoroSpeaker(id: "af_nova",    name: "Nova (US · F)",    accent: "en-US", isFemale: true),
        KokoroSpeaker(id: "af_sky",     name: "Sky (US · F)",     accent: "en-US", isFemale: true),
        KokoroSpeaker(id: "af_alloy",   name: "Alloy (US · F)",   accent: "en-US", isFemale: true),
        KokoroSpeaker(id: "af_jessica", name: "Jessica (US · F)", accent: "en-US", isFemale: true),
        KokoroSpeaker(id: "af_river",   name: "River (US · F)",   accent: "en-US", isFemale: true),
        // US English — Male (9)
        KokoroSpeaker(id: "am_michael", name: "Michael (US · M)", accent: "en-US", isFemale: false),
        KokoroSpeaker(id: "am_fenrir",  name: "Fenrir (US · M)",  accent: "en-US", isFemale: false),
        KokoroSpeaker(id: "am_puck",    name: "Puck (US · M)",    accent: "en-US", isFemale: false),
        KokoroSpeaker(id: "am_echo",    name: "Echo (US · M)",    accent: "en-US", isFemale: false),
        KokoroSpeaker(id: "am_eric",    name: "Eric (US · M)",    accent: "en-US", isFemale: false),
        KokoroSpeaker(id: "am_liam",    name: "Liam (US · M)",    accent: "en-US", isFemale: false),
        KokoroSpeaker(id: "am_onyx",    name: "Onyx (US · M)",    accent: "en-US", isFemale: false),
        KokoroSpeaker(id: "am_santa",   name: "Santa (US · M)",   accent: "en-US", isFemale: false),
        KokoroSpeaker(id: "am_adam",    name: "Adam (US · M)",    accent: "en-US", isFemale: false),
        // UK English — Female (4)
        KokoroSpeaker(id: "bf_emma",     name: "Emma (UK · F)",     accent: "en-GB", isFemale: true),
        KokoroSpeaker(id: "bf_isabella", name: "Isabella (UK · F)", accent: "en-GB", isFemale: true),
        KokoroSpeaker(id: "bf_alice",    name: "Alice (UK · F)",    accent: "en-GB", isFemale: true),
        KokoroSpeaker(id: "bf_lily",     name: "Lily (UK · F)",     accent: "en-GB", isFemale: true),
        // UK English — Male (4)
        KokoroSpeaker(id: "bm_george", name: "George (UK · M)", accent: "en-GB", isFemale: false),
        KokoroSpeaker(id: "bm_fable",  name: "Fable (UK · M)",  accent: "en-GB", isFemale: false),
        KokoroSpeaker(id: "bm_lewis",  name: "Lewis (UK · M)",  accent: "en-GB", isFemale: false),
        KokoroSpeaker(id: "bm_daniel", name: "Daniel (UK · M)", accent: "en-GB", isFemale: false),
    ]

    public static func find(_ id: String) -> KokoroSpeaker? {
        all.first { $0.id == id }
    }
}

// MARK: - Live Custom Voice Configuration (Kokoro Custom)

public struct CustomVoiceConfig: Codable, Equatable, Sendable {
    /// Primary speaker ID (without ".npy"), e.g. "af_heart".
    public var primarySpeaker: String
    /// Secondary speaker ID (without ".npy"), e.g. "af_sky".
    public var secondarySpeaker: String
    /// Blend ratio for the secondary speaker in [0.0, 1.0].
    /// Primary weight = (1.0 - secondaryRatio), Secondary weight = secondaryRatio.
    public var secondaryRatio: Float
    /// Base speaking speed multiplier in [0.75, 1.35].
    public var baseSpeed: Float
    /// Accent / G2P phonemizer language: "en-US" or "en-GB".
    public var language: String

    public static let `default` = CustomVoiceConfig(
        primarySpeaker: "af_heart",
        secondarySpeaker: "af_sky",
        secondaryRatio: 0.30,
        baseSpeed: 0.98,
        language: "en-US"
    )

    public var clampedRatio: Float {
        min(max(secondaryRatio, 0.0), 1.0)
    }

    public var clampedSpeed: Float {
        min(max(baseSpeed, 0.75), 1.35)
    }

    public var isBritish: Bool {
        language.lowercased().hasPrefix("en-gb")
    }

    /// Weighted (npzKey, weight) components for embedding interpolation.
    public var components: [(npzKey: String, weight: Float)] {
        let sec = clampedRatio
        let pri = 1.0 - sec
        let priKey = primarySpeaker.hasSuffix(".npy") ? primarySpeaker : "\(primarySpeaker).npy"
        let secKey = secondarySpeaker.hasSuffix(".npy") ? secondarySpeaker : "\(secondarySpeaker).npy"
        if priKey == secKey || sec <= 0.001 {
            return [(priKey, 1.0)]
        }
        if pri <= 0.001 {
            return [(secKey, 1.0)]
        }
        return [(priKey, pri), (secKey, sec)]
    }

    /// Deterministic cache key for blended MLXArray embeddings.
    public var cacheKey: String {
        let pct = Int((clampedRatio * 100.0).rounded())
        return "custom:\(primarySpeaker)+\(secondarySpeaker):\(pct):\(language)"
    }

    public var summaryText: String {
        let secPct = Int((clampedRatio * 100.0).rounded())
        let priPct = 100 - secPct
        if secPct == 0 || primarySpeaker == secondarySpeaker {
            return "\(primarySpeaker) (100%) · \(String(format: "%.2fx", clampedSpeed)) · \(language)"
        }
        return "\(primarySpeaker) \(priPct)% + \(secondarySpeaker) \(secPct)% · \(String(format: "%.2fx", clampedSpeed)) · \(language)"
    }
}

// MARK: - Persisted Shared Config (config.json)

public struct KokoroConfig: Codable, Equatable, Sendable {
    public var version: Int
    public var latencyProfile: LatencyProfile
    public var customVoice: CustomVoiceConfig
    public var selectedVoiceSuffix: String

    public static let `default` = KokoroConfig(
        version: 2,
        latencyProfile: .balanced,
        customVoice: .default,
        selectedVoiceSuffix: "heart_natural"
    )

    public init(
        version: Int = 2,
        latencyProfile: LatencyProfile = .balanced,
        customVoice: CustomVoiceConfig = .default,
        selectedVoiceSuffix: String = "heart_natural"
    ) {
        self.version = version
        self.latencyProfile = latencyProfile
        self.customVoice = customVoice
        self.selectedVoiceSuffix = selectedVoiceSuffix
    }
}

// MARK: - Sandbox-Safe Atomic Shared File Store (with mtime caching)

public final class KokoroConfigStore {
    public static let shared = KokoroConfigStore()

    private let lock = NSLock()
    private var cachedConfig: KokoroConfig = .default
    private var lastModDate: Date?
    private var lastFileSize: UInt64?

    /// Real user home directory (works identically in sandboxed Host App and Extension).
    public static func realUserHomeURL() -> URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    public static var configDirectoryURL: URL {
        realUserHomeURL()
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("KokoroVoice", isDirectory: true)
    }

    public static var configFileURL: URL {
        configDirectoryURL.appendingPathComponent("config.json", isDirectory: false)
    }

    private init() {
        _ = reloadIfChanged()
    }

    /// Returns the latest config, re-reading `config.json` only when its `mtime` or size changed.
    @discardableResult
    public func reloadIfChanged() -> KokoroConfig {
        lock.lock()
        defer { lock.unlock() }

        let url = Self.configFileURL
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return cachedConfig
        }
        let modDate = attrs[.modificationDate] as? Date
        let fileSize = (attrs[.size] as? NSNumber)?.uint64Value

        if modDate == lastModDate && fileSize == lastFileSize {
            return cachedConfig
        }

        do {
            let data = try Data(contentsOf: url)
            let decoded = try JSONDecoder().decode(KokoroConfig.self, from: data)
            cachedConfig = decoded
            lastModDate = modDate
            lastFileSize = fileSize
        } catch {
            NSLog("KokoroVoice: failed to read \(url.path): \(error.localizedDescription)")
        }
        return cachedConfig
    }

    public func current() -> KokoroConfig {
        reloadIfChanged()
    }

    /// Atomically persists `config` to `~/Library/Application Support/KokoroVoice/config.json`.
    @discardableResult
    public func save(_ config: KokoroConfig) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let dir = Self.configDirectoryURL
        let url = Self.configFileURL
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            try data.write(to: url, options: .atomic)

            cachedConfig = config
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) {
                lastModDate = attrs[.modificationDate] as? Date
                lastFileSize = (attrs[.size] as? NSNumber)?.uint64Value
            }
            return true
        } catch {
            NSLog("KokoroVoice: failed to save \(url.path): \(error.localizedDescription)")
            return false
        }
    }
}
