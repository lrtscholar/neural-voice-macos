//
//  SSML.swift
//  KokoroVoiceExtension
//
//  Turns the system's SSML speech request into clean plain text for Kokoro.
//  Beyond stripping markup it does light **text normalization** so the Misaki
//  G2P pronounces things naturally:
//
//   - markdown links collapse to their visible label; bare URLs simplify to
//     their domain name so read-aloud never spells out long paths/queries
//   - symbols that Misaki drops or mis-guesses are spelled out
//     (~400 -> "approximately 400", 90% -> "90 percent", A → B -> "A to B",
//      & -> "and"); em/en dashes become spoken commas
//   - line breaks become sentence breaks while paragraph breaks are preserved
//     as "\n\n" so the audio unit can insert a natural paragraph pause
//

import Foundation

enum SSML {
    static func plainText(from ssml: String) -> String {
        var text = ssml

        // 1. Drop SSML/XML tags.
        text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)

        // 2. Decode common XML entities (before symbol rules so "&amp;" -> "&" -> "and").
        let entities: [(String, String)] = [
            ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"),
        ]
        for (entity, character) in entities {
            text = text.replacingOccurrences(of: entity, with: character)
        }

        // 3. Simplify markdown links [label](url) -> label before bracket normalization.
        text = text.replacingOccurrences(
            of: #"\[([^\]]+)\]\(https?://[^\s)]+\)"#,
            with: "$1",
            options: .regularExpression
        )

        // 4. Simplify bare URLs to just the domain name.
        text = text.replacingOccurrences(
            of: #"https?://(?:www\.)?([a-zA-Z0-9.-]+)(?:/\S*)?"#,
            with: "$1",
            options: .regularExpression
        )

        // 5. Spell out symbols Misaki can't read cleanly.
        text = normalizeSymbols(text)

        // 6. Preserve paragraph breaks ("\n\n") while turning single line breaks
        //    into sentence breaks for natural pauses and intonation.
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
                if !currentLines.isEmpty {
                    flushParagraph()
                }
            } else {
                currentLines.append(trimmed)
            }
        }
        if !currentLines.isEmpty {
            flushParagraph()
        }

        return paragraphs.joined(separator: "\n\n")
    }

    // MARK: - Rate

    /// Spoken Content encodes its speed slider as `<prosody rate="PERCENT">`,
    /// where 100 = normal speed (the attribute is omitted at the default). Map it
    /// to KokoroSwift's `speed` multiplier (1.0 = normal). Final clamping to
    /// [0.65, 1.40] happens after combining with the voice's calibrated baseSpeed.
    static func speedMultiplier(from ssml: String) -> Float {
        guard let prosody = ssml.range(of: "<prosody"),
              let tagEnd = ssml[prosody.upperBound...].firstIndex(of: ">") else { return 1.0 }
        let tag = ssml[prosody.upperBound..<tagEnd]
        guard let rate = tag.range(of: "rate=\""),
              let valueEnd = tag[rate.upperBound...].firstIndex(of: "\"") else { return 1.0 }
        // Keep only digits + decimal point: the host injects an invisible char
        // into the rate value, which otherwise makes Float("12.5") return nil.
        let value = tag[rate.upperBound..<valueEnd].filter { $0.isNumber || $0 == "." }
        guard let percent = Float(value) else { return 1.0 }
        return min(max(percent / 100.0, 0.65), 1.40)
    }

    // MARK: - Symbol normalization

    private static func normalizeSymbols(_ input: String) -> String {
        var text = input

        func regex(_ pattern: String, _ replacement: String) {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }

        // Number-aware rules first.
        regex(#"~\s*(?=\d)"#, "approximately ")            // ~400 -> approximately 400
        regex(#"(?<=\d)\s*[–—-]\s*(?=\d)"#, " to ")        // 400–500 / 3-5 -> 400 to 500
        regex(#"(?<=\d)\s*%"#, " percent")                 // 90% -> 90 percent
        regex(#"(?<=\d)\s*°"#, " degrees")                 // 20° -> 20 degrees

        // Em-dash / en-dash between words -> natural spoken pause.
        regex(#"[ \t]*[—–][ \t]*"#, ", ")

        // Plain symbol -> word. Multi-character arrows before single chars.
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

        // Turn brackets into commas so parentheticals get natural pauses.
        for bracket in ["(", ")", "[", "]", "{", "}"] {
            text = text.replacingOccurrences(of: bracket, with: ", ")
        }
        // Tidy inserted commas: no space before comma, collapse repeated commas.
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
