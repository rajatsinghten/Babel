// SPDX-License-Identifier: MIT

import Foundation

package enum FormattingMode: String, CaseIterable {
    case off
    case exactPunctuation
    case smartEdit

    package static let legacyKey = "smartFormatting"

    package var menuTitle: String {
        switch self {
        case .off: "Off"
        case .exactPunctuation: "Exact Punctuation"
        case .smartEdit: "Smart Edit"
        }
    }

    package static func current(in defaults: UserDefaults = .standard) -> FormattingMode {
        if let raw = defaults.string(forKey: DefaultsKey.formattingMode),
           let mode = FormattingMode(rawValue: raw) {
            return mode
        }
        return defaults.bool(forKey: legacyKey) ? .exactPunctuation : .off
    }

    package func save(in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: DefaultsKey.formattingMode)
        defaults.set(self != .off, forKey: Self.legacyKey)
    }
}

package enum SmartFormattingLogic {
    private static let refusalPrefixes = [
        "unable to work with", "i cannot", "i can't", "i'm unable", "i am unable",
        "sorry, i can't", "sorry, i cannot", "as an ai",
        "here is the edited", "here is the cleaned", "here is the revised", "here is the transcript",
        "here's the edited", "here's the cleaned", "here's the revised", "here's the transcript",
        "sure, here"
    ]

    private static let maximumVocabularyEntries = 100
    private static let maximumVocabularyCharacters = 1_000
    private static let structuralTags = ["<vocabulary>", "</vocabulary>", "<transcript>", "</transcript>"]

    package static func boundedVocabulary(_ vocabulary: [String]) -> [String] {
        var result: [String] = []
        var totalCharacters = 0
        for entry in vocabulary {
            let cleaned = stripTags(entry)
                .replacingOccurrences(of: "\r", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespaces)
            guard !cleaned.isEmpty else { continue }
            let added = cleaned.count + (result.isEmpty ? 0 : 1)
            guard result.count < maximumVocabularyEntries,
                  totalCharacters + added <= maximumVocabularyCharacters else { break }
            result.append(cleaned)
            totalCharacters += added
        }
        return result
    }

    package static func transcriptPrompt(for text: String, vocabulary: [String] = []) -> String {
        let escaped = text.replacingOccurrences(
            of: "</transcript>",
            with: "",
            options: .caseInsensitive
        )
        let bounded = boundedVocabulary(vocabulary)
        guard !bounded.isEmpty else {
            return "<transcript>\n\(escaped)\n</transcript>"
        }
        return "<vocabulary>\n\(bounded.joined(separator: "\n"))\n</vocabulary>\n<transcript>\n\(escaped)\n</transcript>"
    }

    package static func terminalInstructions(base: String, vocabulary: [String]) -> String {
        let bounded = boundedVocabulary(vocabulary)
        guard !bounded.isEmpty else { return base }
        return """
            \(base)
            Preferred spellings (use when a word or sound-alike clearly matches): \(bounded.joined(separator: ", ")).
            """
    }

    package static func cleanedResponse(
        _ response: String,
        from input: String,
        allowInlineBackticks: Bool
    ) -> String {
        let trimmedInput = input.trimmingCharacters(in: .whitespacesAndNewlines)
        var answer = response.trimmingCharacters(in: .whitespacesAndNewlines)
        answer = stripEchoedVocabularyBlock(answer)
        answer = stripWrappingTranscriptTags(answer)
        if answer.contains("```") && !trimmedInput.contains("```") { return "" }
        if !allowInlineBackticks && answer.contains("`") && !trimmedInput.contains("`") { return "" }

        let quotePairs: [Character: Character] = ["\"": "\"", "“": "”", "«": "»"]
        if let first = answer.first,
           let closing = quotePairs[first],
           answer.last == closing,
           answer.count > 2,
           let inputFirst = trimmedInput.first,
           quotePairs[inputFirst] == nil {
            let inner = answer.dropFirst().dropLast()
            if !inner.contains(closing) {
                answer = inner.trimmingCharacters(in: .whitespacesAndNewlines)
                answer = stripEchoedVocabularyBlock(answer)
                answer = stripWrappingTranscriptTags(answer)
            }
        }
        return answer
    }

    package static func isValidSmartEdit(
        _ output: String,
        from input: String,
        allowMarkdown: Bool
    ) -> Bool {
        let normalizedOutput = normalizeApostrophes(output).lowercased()
        let trimmedInput = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedInput = normalizeApostrophes(trimmedInput).lowercased()

        for prefix in refusalPrefixes where normalizedOutput.hasPrefix(prefix) && !normalizedInput.contains(prefix) {
            return false
        }
        guard output.count <= max(trimmedInput.count * 2 + 120, 240) else { return false }
        if !allowMarkdown {
            if output.contains("`") && !trimmedInput.contains("`") { return false }
            if output.contains("**") && !trimmedInput.contains("**") { return false }
            if hasMarkdownHeading(output) && !hasMarkdownHeading(trimmedInput) { return false }
        }
        return true
    }

    package static func preservesWords(_ output: String, from input: String) -> Bool {
        words(input) == words(output)
    }

    private static func stripTags(_ text: String) -> String {
        var result = text
        for tag in structuralTags {
            result = result.replacingOccurrences(of: tag, with: "", options: .caseInsensitive)
        }
        return result
    }

    private static func stripEchoedVocabularyBlock(_ text: String) -> String {
        let openTag = "<vocabulary>"
        let closeTag = "</vocabulary>"
        guard text.lowercased().hasPrefix(openTag),
              let closeRange = text.range(of: closeTag, options: .caseInsensitive) else {
            return text
        }
        return text[closeRange.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripWrappingTranscriptTags(_ text: String) -> String {
        var result = text
        let openTag = "<transcript>"
        let closeTag = "</transcript>"
        while result.lowercased().hasPrefix(openTag) && result.lowercased().hasSuffix(closeTag),
              result.count >= openTag.count + closeTag.count {
            result = result
                .dropFirst(openTag.count)
                .dropLast(closeTag.count)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }

    private static func hasMarkdownHeading(_ text: String) -> Bool {
        text.split(whereSeparator: \.isNewline).contains { line in
            let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
            guard trimmed.first == "#" else { return false }
            let afterHashes = trimmed.drop(while: { $0 == "#" })
            return afterHashes.first == " "
        }
    }

    private static func normalizeApostrophes(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.replacingOccurrences(of: "’", with: "'")
    }

    private static func words(_ text: String) -> [String] {
        let normalized = normalizeApostrophes(text).lowercased()
        return normalized.matches(
            of: #/[+−-]?\p{Sc}?[\p{N}]+(?:[.:,/][\p{N}]+)*%?|[\p{L}\p{M}\p{N}]+(?:['-][\p{L}\p{M}\p{N}]+)*/#
        ).map { String($0.output) }
    }
}
