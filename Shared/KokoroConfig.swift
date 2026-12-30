//
//  KokoroConfig.swift
//  KokoroVoice v2.2 (Shared between Host App, Menu Bar, & AudioUnit Extension)
//
//  Live IPC configuration stored at:
//    ~/Library/Application Support/KokoroVoice/config.json
//
//  Supports:
//    - 3 global Apple Silicon Latency & Efficiency Profiles
//    - Independent per-voice settings & 5 curated presets per voice
//    - Live 28-speaker Custom Voice Blender (Kokoro Custom)
//    - Accuracy-first text normalization toggles + custom pronunciation lexicon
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

    public var firstChunkChars: Int {
        switch self {
        case .ultraLow: return 48
        case .balanced: return 90
        case .studio: return 180
        }
    }

    public var firstClauseMinIndex: Int {
        switch self {
        case .ultraLow: return 20
        case .balanced: return 35
        case .studio: return 60
        }
    }

    public var maxChunkChars: Int {
        switch self {
        case .ultraLow: return 160
        case .balanced: return 280
        case .studio: return 420
        }
    }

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

// MARK: - Per-Voice Tuning Settings & 5 Curated Presets (v2.2)

public struct VoiceTuningSettings: Codable, Equatable, Sendable {
    public var presetID: String
    public var baseSpeed: Float
    public var firstChunkChars: Int
    public var maxChunkChars: Int
    public var leadingSilenceMs: Double
    public var sentenceTrailingMs: Double
    public var paragraphTrailingMs: Double
    public var seamFadeMs: Double
    public var softClipKnee: Float
    public var mlxCacheLimitMB: Int

    public init(
        presetID: String = "natural-daily",
        baseSpeed: Float = 0.98,
        firstChunkChars: Int = 90,
        maxChunkChars: Int = 280,
        leadingSilenceMs: Double = 20,
        sentenceTrailingMs: Double = 240,
        paragraphTrailingMs: Double = 420,
        seamFadeMs: Double = 8,
        softClipKnee: Float = 0.95,
        mlxCacheLimitMB: Int = 256
    ) {
        self.presetID = presetID
        self.baseSpeed = baseSpeed
        self.firstChunkChars = firstChunkChars
        self.maxChunkChars = maxChunkChars
        self.leadingSilenceMs = leadingSilenceMs
        self.sentenceTrailingMs = sentenceTrailingMs
        self.paragraphTrailingMs = paragraphTrailingMs
        self.seamFadeMs = seamFadeMs
        self.softClipKnee = softClipKnee
        self.mlxCacheLimitMB = mlxCacheLimitMB
    }

    public var firstClauseMinIndex: Int {
        max(16, min(60, firstChunkChars / 2))
    }

    public var clauseTrailingMs: Double {
        max(40, min(sentenceTrailingMs, sentenceTrailingMs * 0.48))
    }

    public var clampedSpeed: Float { min(max(baseSpeed, 0.70), 1.35) }
    public var clampedKnee: Float { min(max(softClipKnee, 0.70), 0.99) }
    public var clampedCacheMB: Int { min(max(mlxCacheLimitMB, 32), 1024) }

    public static func fromProfile(_ profile: LatencyProfile, baseSpeed: Float = 0.98) -> VoiceTuningSettings {
        VoiceTuningSettings(
            presetID: profile.rawValue,
            baseSpeed: baseSpeed,
            firstChunkChars: profile.firstChunkChars,
            maxChunkChars: profile.maxChunkChars,
            leadingSilenceMs: profile.leadingSilenceMs,
            sentenceTrailingMs: profile.sentenceTrailingMs,
            paragraphTrailingMs: profile.paragraphTrailingMs,
            seamFadeMs: profile.seamFadeMs,
            softClipKnee: 0.95,
            mlxCacheLimitMB: profile.mlxCacheLimitMB
        )
    }
}

public struct VoicePresetDefinition: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let summary: String
    public let settings: VoiceTuningSettings

    public static let all: [VoicePresetDefinition] = [
        VoicePresetDefinition(
            id: "instant-voiceover",
            name: "Instant VoiceOver",
            summary: "Lowest TTFA for screen readers & quick alerts.",
            settings: VoiceTuningSettings(
                presetID: "instant-voiceover",
                baseSpeed: 1.08,
                firstChunkChars: 48,
                maxChunkChars: 160,
                leadingSilenceMs: 10,
                sentenceTrailingMs: 150,
                paragraphTrailingMs: 280,
                seamFadeMs: 6,
                softClipKnee: 0.95,
                mlxCacheLimitMB: 64
            )
        ),
        VoicePresetDefinition(
            id: "natural-daily",
            name: "Natural Daily",
            summary: "Balanced responsiveness & warm phrasing.",
            settings: VoiceTuningSettings(
                presetID: "natural-daily",
                baseSpeed: 0.98,
                firstChunkChars: 90,
                maxChunkChars: 280,
                leadingSilenceMs: 20,
                sentenceTrailingMs: 240,
                paragraphTrailingMs: 420,
                seamFadeMs: 8,
                softClipKnee: 0.95,
                mlxCacheLimitMB: 256
            )
        ),
        VoicePresetDefinition(
            id: "studio-narration",
            name: "Studio Narration",
            summary: "Rich multi-sentence intonation & clean dynamics.",
            settings: VoiceTuningSettings(
                presetID: "studio-narration",
                baseSpeed: 0.95,
                firstChunkChars: 140,
                maxChunkChars: 360,
                leadingSilenceMs: 25,
                sentenceTrailingMs: 280,
                paragraphTrailingMs: 480,
                seamFadeMs: 10,
                softClipKnee: 0.96,
                mlxCacheLimitMB: 512
            )
        ),
        VoicePresetDefinition(
            id: "technical-docs",
            name: "Technical Docs",
            summary: "Measured clarity for code, numbers, and acronyms.",
            settings: VoiceTuningSettings(
                presetID: "technical-docs",
                baseSpeed: 0.94,
                firstChunkChars: 110,
                maxChunkChars: 300,
                leadingSilenceMs: 20,
                sentenceTrailingMs: 260,
                paragraphTrailingMs: 450,
                seamFadeMs: 8,
                softClipKnee: 0.95,
                mlxCacheLimitMB: 256
            )
        ),
        VoicePresetDefinition(
            id: "audiobook-warm",
            name: "Audiobook Warm",
            summary: "Unhurried breathing pauses & maximum context window.",
            settings: VoiceTuningSettings(
                presetID: "audiobook-warm",
                baseSpeed: 0.92,
                firstChunkChars: 180,
                maxChunkChars: 420,
                leadingSilenceMs: 35,
                sentenceTrailingMs: 340,
                paragraphTrailingMs: 560,
                seamFadeMs: 12,
                softClipKnee: 0.96,
                mlxCacheLimitMB: 512
            )
        ),
    ]

    public static func find(_ id: String) -> VoicePresetDefinition? {
        all.first { $0.id == id }
    }
}

// MARK: - Accuracy & Pronunciation Lexicon Settings (v2.2)

public struct AccuracySettings: Codable, Equatable, Sendable {
    public var expandUnits: Bool
    public var expandCurrency: Bool
    public var expandVersions: Bool
    public var expandAcronyms: Bool
    public var splitCodeIdentifiers: Bool
    public var normalizeURLs: Bool
    public var pronunciationOverrides: [String: String]

    public static let defaultLexicon: [String: String] = [
        "Kokoro": "Koh-koh-roh",
        "MLX": "M L X",
        "ONNX": "on-icks",
        "macOS": "Mac O S",
        "iPadOS": "iPad O S",
    ]

    public static let `default` = AccuracySettings(
        expandUnits: true,
        expandCurrency: true,
        expandVersions: true,
        expandAcronyms: true,
        splitCodeIdentifiers: false,
        normalizeURLs: true,
        pronunciationOverrides: defaultLexicon
    )

    public init(
        expandUnits: Bool = true,
        expandCurrency: Bool = true,
        expandVersions: Bool = true,
        expandAcronyms: Bool = true,
        splitCodeIdentifiers: Bool = false,
        normalizeURLs: Bool = true,
        pronunciationOverrides: [String: String] = defaultLexicon
    ) {
        self.expandUnits = expandUnits
        self.expandCurrency = expandCurrency
        self.expandVersions = expandVersions
        self.expandAcronyms = expandAcronyms
        self.splitCodeIdentifiers = splitCodeIdentifiers
        self.normalizeURLs = normalizeURLs
        self.pronunciationOverrides = pronunciationOverrides
    }
}

// MARK: - All 28 Kokoro Speakers in voices.npz

public struct KokoroSpeaker: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let accent: String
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
    public var primarySpeaker: String
    public var secondarySpeaker: String
    public var secondaryRatio: Float
    public var baseSpeed: Float
    public var language: String

    public static let `default` = CustomVoiceConfig(
        primarySpeaker: "af_heart",
        secondarySpeaker: "af_sky",
        secondaryRatio: 0.30,
        baseSpeed: 0.98,
        language: "en-US"
    )

    public var clampedRatio: Float { min(max(secondaryRatio, 0.0), 1.0) }
    public var clampedSpeed: Float { min(max(baseSpeed, 0.75), 1.35) }
    public var isBritish: Bool { language.lowercased().hasPrefix("en-gb") }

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

// MARK: - Persisted Shared Config (config.json, backward-compatible with v2.0/v2.1)

public struct KokoroConfig: Codable, Equatable, Sendable {
    public var version: Int
    public var latencyProfile: LatencyProfile
    public var customVoice: CustomVoiceConfig
    public var selectedVoiceSuffix: String
    public var voiceSettings: [String: VoiceTuningSettings]
    public var accuracy: AccuracySettings

    public static let `default` = KokoroConfig(
        version: 3,
        latencyProfile: .balanced,
        customVoice: .default,
        selectedVoiceSuffix: "heart_natural",
        voiceSettings: [:],
        accuracy: .default
    )

    public init(
        version: Int = 3,
        latencyProfile: LatencyProfile = .balanced,
        customVoice: CustomVoiceConfig = .default,
        selectedVoiceSuffix: String = "heart_natural",
        voiceSettings: [String: VoiceTuningSettings] = [:],
        accuracy: AccuracySettings = .default
    ) {
        self.version = version
        self.latencyProfile = latencyProfile
        self.customVoice = customVoice
        self.selectedVoiceSuffix = selectedVoiceSuffix
        self.voiceSettings = voiceSettings
        self.accuracy = accuracy
    }

    enum CodingKeys: String, CodingKey {
        case version
        case latencyProfile
        case customVoice
        case selectedVoiceSuffix
        case voiceSettings
        case accuracy
    }

    /// Custom decoder keeps v2.0/v2.1 `config.json` files 100% compatible.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 2
        latencyProfile = try c.decodeIfPresent(LatencyProfile.self, forKey: .latencyProfile) ?? .balanced
        customVoice = try c.decodeIfPresent(CustomVoiceConfig.self, forKey: .customVoice) ?? .default
        selectedVoiceSuffix = try c.decodeIfPresent(String.self, forKey: .selectedVoiceSuffix) ?? "heart_natural"
        voiceSettings = try c.decodeIfPresent([String: VoiceTuningSettings].self, forKey: .voiceSettings) ?? [:]
        accuracy = try c.decodeIfPresent(AccuracySettings.self, forKey: .accuracy) ?? .default
    }

    /// Returns per-voice tuned settings if customized, else inherits the active global latencyProfile.
    public func effectiveTuning(forVoiceSuffix suffix: String, fallbackBaseSpeed: Float) -> VoiceTuningSettings {
        if let override = voiceSettings[suffix] {
            return override
        }
        return VoiceTuningSettings.fromProfile(latencyProfile, baseSpeed: fallbackBaseSpeed)
    }
}

// MARK: - Sandbox-Safe Atomic Shared File Store (with mtime caching)

public final class KokoroConfigStore {
    public static let shared = KokoroConfigStore()

    private let lock = NSLock()
    private var cachedConfig: KokoroConfig = .default
    private var lastModDate: Date?
    private var lastFileSize: UInt64?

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
