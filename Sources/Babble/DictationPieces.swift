// SPDX-License-Identifier: MIT
// Ported from Utter's src-tauri/src/pipeline/pieces.rs (MIT, Copyright (c) 2026 Stroiko).

import Foundation

struct DictationPieces {
    static let sampleRate = 16_000
    private static let frame = sampleRate / 50
    private static let context = 3 * sampleRate
    private static let preferredLength = 15 * sampleRate
    private static let maximumLength = 30 * sampleRate
    private static let minimumLength = 5 * sampleRate

    private var audio: [Float] = []
    private var done = 0
    private var words: [String] = []

    mutating func append(_ samples: [Float]) { audio.append(contentsOf: samples) }

    mutating func advance(using engine: Parakeet, vocabulary: [String]) throws {
        while let cut = nextCut() {
            try recognize(upTo: cut, end: cut + Self.context, using: engine, vocabulary: vocabulary)
        }
    }

    mutating func finish(using engine: Parakeet, vocabulary: [String]) throws -> String {
        try advance(using: engine, vocabulary: vocabulary)
        if done == 0 { return try engine.recognize(audio[...], vocabulary: vocabulary).text }
        try recognize(upTo: Int.max, end: audio.count, using: engine, vocabulary: vocabulary)
        return words.joined(separator: " ")
    }

    private mutating func recognize(upTo cut: Int, end: Int, using engine: Parakeet, vocabulary: [String]) throws {
        let start = max(0, done - Self.context)
        let result = try engine.recognize(audio[start..<end], vocabulary: vocabulary, timed: true)
        for word in result.words {
            let midpoint = start + word.midpointMilliseconds * (Self.sampleRate / 1_000)
            if midpoint >= done, midpoint < cut, !word.text.isEmpty { words.append(word.text) }
        }
        done = cut
    }

    private func nextCut() -> Int? {
        let waiting = audio.count - done
        guard waiting >= Self.preferredLength + Self.context else { return nil }
        let limit = min(waiting - Self.context, Self.maximumLength) / Self.frame
        let levels = (0..<limit).map { index in
            let start = done + index * Self.frame
            let energy = audio[start..<(start + Self.frame)].reduce(Float.zero) { $0 + $1 * $1 }
            return sqrt(energy / Float(Self.frame))
        }
        let first = Self.minimumLength / Self.frame
        let preferred = Self.preferredLength / Self.frame
        let early = levels.prefix(preferred)
        if let pause = Self.pause(in: early, from: first, within: preferred, length: 15) {
            return done + pause * Self.frame
        }
        if let pause = Self.pause(in: levels[...], from: first, within: preferred, length: 15) {
            return done + pause * Self.frame
        }
        guard waiting >= Self.maximumLength + Self.context else { return nil }
        if let gap = Self.pause(in: levels[...], from: first, within: preferred, length: 5) {
            return done + gap * Self.frame
        }

        func energy(at start: Int) -> Float {
            levels[start..<(start + 5)].reduce(0) { $0 + $1 * $1 }
        }
        let quietest = (first...(levels.count - 5)).min { energy(at: $0) < energy(at: $1) }!
        return done + (quietest + 2) * Self.frame
    }

    private static func pause(in levels: ArraySlice<Float>, from first: Int, within preferred: Int, length: Int) -> Int? {
        let sorted = levels.sorted()
        let loud = sorted[sorted.count * 95 / 100]
        let noise = sorted[sorted.count * 2 / 100]
        let threshold = min(max(loud * 0.1, noise * 1.5), loud * 0.5)
        var best: Int?
        var start = first
        while start < levels.endIndex {
            guard levels[start] <= threshold else {
                start += 1
                continue
            }
            var end = start + 1
            while end < levels.endIndex, levels[end] <= threshold { end += 1 }
            if end - start >= length {
                let middle = (start + end) / 2
                if middle > preferred { return best ?? middle }
                best = middle
            }
            start = end
        }
        return best
    }
}
