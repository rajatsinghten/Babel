// SPDX-License-Identifier: MIT

import Foundation

package enum DictationLibraryLogic {
    package static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty", "org.alacritty", "net.kovidgoyal.kitty", "com.github.wez.wezterm"
    ]

    package static func isTerminalBundleID(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return terminalBundleIDs.contains(bundleID)
    }

    package static func vocabulary(from raw: String) -> [String] {
        var seen: Set<String> = []
        return raw.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.contains("\0") && seen.insert($0.lowercased()).inserted }
    }

    package static func expandSnippets(in text: String, using rawSnippets: String) -> String {
        var expansions: [String: String] = [:]
        for line in rawSnippets.split(whereSeparator: \.isNewline) {
            let pair = line.split(separator: "=", maxSplits: 1)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, !pair[0].isEmpty, !pair[1].isEmpty {
                let key = pair[0].precomposedStringWithCanonicalMapping.lowercased()
                expansions[key] = pair[1]
            }
        }

        let phrases = expansions.keys.sorted {
            $0.count == $1.count ? $0 < $1 : $0.count > $1.count
        }.map(NSRegularExpression.escapedPattern(for:))
        guard !phrases.isEmpty,
              let pattern = try? NSRegularExpression(
                  pattern: "(?<![\\p{L}\\p{N}_])(?:\(phrases.joined(separator: "|")))(?![\\p{L}\\p{N}_])",
                  options: [.caseInsensitive]
              ) else { return text }

        let normalizedText = text.precomposedStringWithCanonicalMapping
        let expanded = NSMutableString(string: normalizedText)
        let matches = pattern.matches(in: normalizedText, range: NSRange(normalizedText.startIndex..., in: normalizedText))
        for match in matches.reversed() {
            guard let range = Range(match.range, in: normalizedText) else { continue }
            let key = String(normalizedText[range]).precomposedStringWithCanonicalMapping.lowercased()
            guard let replacement = expansions[key] else { continue }
            expanded.replaceCharacters(in: match.range, with: replacement)
        }
        return expanded as String
    }
}
