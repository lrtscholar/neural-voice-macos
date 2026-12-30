//
//  SSML.swift
//  KokoroVoiceExtension
//
//  Accuracy-first SSML stripping and natural-speech text normalization for Kokoro.
//  Supports configurable currency, version, technical unit, acronym, optional
//  code-identifier splitting, URL simplification, and custom pronunciation overrides.
//

import Foundation

enum SSML {
    private static let acronymMap: [(term: String, spoken: String)] = [
        ("macOS", "Mac O S"),
        ("iPadOS", "iPad O S"),
        ("iOS", "I O S"),
        ("Wi-Fi", "Why-Fye"),
        ("VRAM", "V RAM"),
        ("CUDA", "Coo-da"),
        ("SQL", "sequel"),
        ("JSON", "Jason"),
        ("ONNX", "on-icks"),
        ("MLX", "M L X"),
        ("API", "A P I"),
        ("CLI", "C L I"),
        ("TTS", "T T S"),
        ("STT", "S T T"),
        ("ASR", "A S R"),
        ("CPU", "C P U"),
        ("GPU", "G P U"),
        ("URL", "U R L"),
        ("PDF", "P D F"),
    ]

    static func plainText(from ssml: String, accuracy: AccuracySettings? = nil) -> String {
        var text = ssml

        // 1. Drop SSML/XML tags.
        text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)

        // 2. Decode common XML entities.
        let entities: [(String, String)] = [
            ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"),
        ]
        for (entity, character) in entities {
            text = text.replacingOccurrences(of: entity, with: character)
        }

        // 3. URL & markdown link simplification.
        if accuracy == nil || accuracy?.normalizeURLs == true {
            text = text.replacingOccurrences(
                of: #"\[([^\]]+)\]\(https?://[^\s)]+\)"#,
                with: "$1",
                options: .regularExpression
            )
            text = text.replacingOccurrences(
                of: #"https?://(?:www\.)?([a-zA-Z0-9.-]+)(?:/\S*)?"#,
                with: "$1",
                options: .regularExpression
            )
        }

        // 4. Configurable accuracy normalization & custom pronunciation lexicon.
        if let acc = accuracy {
            if !acc.pronunciationOverrides.isEmpty {
                text = applyPronunciationOverrides(text, overrides: acc.pronunciationOverrides)
            }
            if acc.expandCurrency {
                text = expandCurrency(text)
            }
            if acc.expandVersions {
                text = expandVersions(text)
            }
            if acc.expandUnits {
                text = expandUnits(text)
            }
            if acc.expandAcronyms {
                text = expandAcronyms(text)
            }
            if acc.splitCodeIdentifiers {
                text = splitCodeIdentifiers(text)
            }
        }

        // 5. Spell out symbols Misaki can't read cleanly.
        text = normalizeSymbols(text)

        // 6. Preserve paragraph breaks ("\n\n") while turning single line breaks into sentence breaks.
        let rawParagraphs = text.components(separatedBy: "\n")
        var paragraphs: [String] = []
        var currentLines: [String] = []

        func flushParagraph() {
            let joined = currentLines.joined(separator: "\n")
            let normalized = normalizeLineBreaks(joined)
                .replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !normalized.isEmpty {
                paragraphs.append(normalized)
            }
            currentLines.removeAll(keepingCapacity: true)
        }

        for rawLine in rawParagraphs {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                if !currentLines.isEmpty { flushParagraph() }
            } else {
                currentLines.append(trimmed)
            }
        }
        if !currentLines.isEmpty { flushParagraph() }

        return paragraphs.joined(separator: "\n\n")
    }

    // MARK: - Rate

    static func speedMultiplier(from ssml: String) -> Float {
        guard let prosody = ssml.range(of: "<prosody"),
              let tagEnd = ssml[prosody.upperBound...].firstIndex(of: ">") else { return 1.0 }
        let tag = ssml[prosody.upperBound..<tagEnd]
        guard let rate = tag.range(of: "rate=\""),
              let valueEnd = tag[rate.upperBound...].firstIndex(of: "\"") else { return 1.0 }
        let value = tag[rate.upperBound..<valueEnd].filter { $0.isNumber || $0 == "." }
        guard let percent = Float(value) else { return 1.0 }
        return min(max(percent / 100.0, 0.65), 1.40)
    }

    // MARK: - Accuracy Normalizers

    private static func applyPronunciationOverrides(_ input: String, overrides: [String: String]) -> String {
        var text = input
        for term in overrides.keys.sorted(by: { $0.count > $1.count }) {
            let cleanTerm = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanTerm.isEmpty,
                  let spoken = overrides[term]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !spoken.isEmpty else { continue }
            let escaped = NSRegularExpression.escapedPattern(for: cleanTerm)
            let pattern = "(?<!\\w)\(escaped)(?!\\w)"
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let nsRange = NSRange(text.startIndex..., in: text)
                let template = NSRegularExpression.escapedTemplate(for: spoken)
                text = regex.stringByReplacingMatches(in: text, range: nsRange, withTemplate: template)
            }
        }
        return text
    }

    private static func expandCurrency(_ input: String) -> String {
        var text = input
        // $500k / $2.5M / $1.2B
        if let re = try? NSRegularExpression(pattern: #"\$\s*(\d+(?:\.\d+)?)\s*([kKmMbB])\b"#) {
            let matches = re.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed()
            for m in matches {
                guard let fullRange = Range(m.range, in: text),
                      let numRange = Range(m.range(at: 1), in: text),
                      let sufRange = Range(m.range(at: 2), in: text) else { continue }
                let scale: String
                switch text[sufRange].lowercased() {
                case "k": scale = "thousand"
                case "m": scale = "million"
                default: scale = "billion"
                }
                text.replaceSubrange(fullRange, with: "\(text[numRange]) \(scale) dollars")
            }
        }
        // $19.99
        if let re = try? NSRegularExpression(pattern: #"\$\s*(\d+)\.(\d{2})\b"#) {
            let matches = re.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed()
            for m in matches {
                guard let fullRange = Range(m.range, in: text),
                      let dRange = Range(m.range(at: 1), in: text),
                      let cRange = Range(m.range(at: 2), in: text),
                      let dVal = Int(text[dRange]),
                      let cVal = Int(text[cRange]) else { continue }
                let dWord = dVal == 1 ? "dollar" : "dollars"
                if cVal == 0 {
                    text.replaceSubrange(fullRange, with: "\(dVal) \(dWord)")
                } else {
                    let cWord = cVal == 1 ? "cent" : "cents"
                    text.replaceSubrange(fullRange, with: "\(dVal) \(dWord) and \(cVal) \(cWord)")
                }
            }
        }
        // $40 / $1,200
        if let re = try? NSRegularExpression(pattern: #"\$\s*(\d{1,3}(?:,\d{3})+|\d+)\b"#) {
            let matches = re.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed()
            for m in matches {
                guard let fullRange = Range(m.range, in: text),
                      let nRange = Range(m.range(at: 1), in: text) else { continue }
                let raw = text[nRange].replacingOccurrences(of: ",", with: "")
                let word = raw == "1" ? "dollar" : "dollars"
                text.replaceSubrange(fullRange, with: "\(text[nRange]) \(word)")
            }
        }
        return text
    }

    private static func expandVersions(_ input: String) -> String {
        var text = input
        if let re = try? NSRegularExpression(pattern: #"\bv(\d+)\.(\d+)(?:\.(\d+))?\b"#) {
            let matches = re.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed()
            for m in matches {
                guard let fullRange = Range(m.range, in: text),
                      let majRange = Range(m.range(at: 1), in: text),
                      let minRange = Range(m.range(at: 2), in: text) else { continue }
                var parts = [String(text[majRange]), String(text[minRange])]
                if m.range(at: 3).location != NSNotFound, let pRange = Range(m.range(at: 3), in: text) {
                    parts.append(String(text[pRange]))
                }
                text.replaceSubrange(fullRange, with: "version " + parts.joined(separator: " point "))
            }
        }
        return text
    }

    private static func expandUnits(_ input: String) -> String {
        var text = input
        let rules: [(String, String, NSRegularExpression.Options)] = [
            (#"(?<=\d)\s*GB/s\b"#, " gigabytes per second", []),
            (#"(?<=\d)\s*MB/s\b"#, " megabytes per second", []),
            (#"(?<=\d)\s*kHz\b"#, " kilohertz", [.caseInsensitive]),
            (#"(?<=\d)\s*MHz\b"#, " megahertz", [.caseInsensitive]),
            (#"(?<=\d)\s*GHz\b"#, " gigahertz", [.caseInsensitive]),
            (#"(?<=\d)\s*kbps\b"#, " kilobits per second", [.caseInsensitive]),
            (#"(?<=\d)\s*ms\b"#, " milliseconds", []),
            (#"(?<=\d)\s*TB\b"#, " terabytes", []),
            (#"(?<=\d)\s*GB\b"#, " gigabytes", []),
            (#"(?<=\d)\s*MB\b"#, " megabytes", []),
        ]
        for (pattern, replacement, opts) in rules {
            if let re = try? NSRegularExpression(pattern: pattern, options: opts) {
                let nsRange = NSRange(text.startIndex..., in: text)
                text = re.stringByReplacingMatches(in: text, range: nsRange, withTemplate: replacement)
            }
        }
        return text
    }

    private static func expandAcronyms(_ input: String) -> String {
        var text = input
        for entry in acronymMap {
            let escaped = NSRegularExpression.escapedPattern(for: entry.term)
            if let re = try? NSRegularExpression(pattern: "(?<!\\w)\(escaped)(?!\\w)") {
                let nsRange = NSRange(text.startIndex..., in: text)
                let template = NSRegularExpression.escapedTemplate(for: entry.spoken)
                text = re.stringByReplacingMatches(in: text, range: nsRange, withTemplate: template)
            }
        }
        return text
    }

    private static func splitCodeIdentifiers(_ input: String) -> String {
        var text = input
        if let snake = try? NSRegularExpression(pattern: #"\b([a-zA-Z0-9]+(?:_[a-zA-Z0-9]+)+)\b"#) {
            let matches = snake.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed()
            for m in matches {
                if let r = Range(m.range(at: 1), in: text) {
                    text.replaceSubrange(r, with: text[r].replacingOccurrences(of: "_", with: " "))
                }
            }
        }
        if let camel = try? NSRegularExpression(pattern: #"(?<=[a-z0-9])(?=[A-Z])"#) {
            let nsRange = NSRange(text.startIndex..., in: text)
            text = camel.stringByReplacingMatches(in: text, range: nsRange, withTemplate: " ")
        }
        return text
    }

    // MARK: - Symbol normalization

    private static func normalizeSymbols(_ input: String) -> String {
        var text = input

        func regex(_ pattern: String, _ replacement: String) {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }

        regex(#"~\s*(?=\d)"#, "approximately ")
        regex(#"(?<=\d)\s*[–—-]\s*(?=\d)"#, " to ")
        regex(#"(?<=\d)\s*%"#, " percent")
        regex(#"(?<=\d)\s*°"#, " degrees")
        regex(#"[ \t]*[—–][ \t]*"#, ", ")

        let literal: [(String, String)] = [
            ("-->", " to "), ("->", " to "), ("=>", " to "),
            ("→", " to "), ("⇒", " to "), ("←", " from "),
            ("&", " and "), ("%", " percent"), ("@", " at "),
            ("×", " times "), ("÷", " divided by "), ("±", " plus or minus "),
            ("°", " degrees "), ("=", " equals "), ("≈", " approximately "),
            ("•", ", "), ("·", " "), ("~", " "),
            ("*", " "), ("`", " "), ("|", " "),
        ]
        for (from, to) in literal {
            text = text.replacingOccurrences(of: from, with: to)
        }

        for bracket in ["(", ")", "[", "]", "{", "}"] {
            text = text.replacingOccurrences(of: bracket, with: ", ")
        }
        text = text.replacingOccurrences(of: #"[ \t]+,"#, with: ",", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(,[ \t]*){2,}"#, with: ", ", options: .regularExpression)
        return text
    }

    // MARK: - Structure → sentence breaks

    private static func normalizeLineBreaks(_ input: String) -> String {
        let terminalPunctuation: Set<Character> = [".", "!", "?", "…"]
        var lines: [String] = []
        for rawLine in input.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if let last = line.last, terminalPunctuation.contains(last) {
                lines.append(line)
            } else {
                let trimmed = line.replacingOccurrences(of: "[,;:]+$", with: "", options: .regularExpression)
                lines.append(trimmed + ".")
            }
        }
        return lines.joined(separator: " ")
    }
}
