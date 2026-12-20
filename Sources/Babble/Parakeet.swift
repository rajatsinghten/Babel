// SPDX-License-Identifier: MIT

import CTranscribe
import Foundation

struct TimedWord {
    let text: String
    let midpointMilliseconds: Int
}

/// Owned by the serial inference queue. Native result pointers are copied before the next run.
final class Parakeet {
    private let session: OpaquePointer

    init(url: URL) throws {
        Self.configureLogging()
        var load = transcribe_model_load_params()
        transcribe_model_load_params_init(&load)
        var parameters = transcribe_session_params()
        transcribe_session_params_init(&parameters)
        var opened: OpaquePointer?
        let status = url.path.withCString { transcribe_open($0, &load, &parameters, &opened) }
        try Self.check(status)
        guard let opened else { throw EngineError(message: "Could not open the Parakeet session.") }
        session = opened
    }

    deinit { transcribe_session_free(session) }

    func recognize(
        _ samples: ArraySlice<Float>, vocabulary: [String], timed: Bool = false
    ) throws -> (text: String, words: [TimedWord]) {
        guard !samples.isEmpty else { return ("", []) }

        var parameters = transcribe_run_params()
        transcribe_run_params_init(&parameters)
        if timed { parameters.timestamps = TRANSCRIBE_TIMESTAMPS_WORD }

        let terms = vocabulary.map { strdup($0) }
        defer { for term in terms { free(term) } }
        let pointers = terms.compactMap { $0 }.map { Optional(UnsafePointer($0)) }
        let status = pointers.withUnsafeBufferPointer { vocabulary in
            parameters.vocabulary = vocabulary.baseAddress
            parameters.n_vocabulary = Int32(vocabulary.count)
            return samples.withUnsafeBufferPointer { audio in
                transcribe_run(session, audio.baseAddress, Int32(audio.count), &parameters)
            }
        }
        try Self.check(status)

        let text = transcribe_full_text(session).map { String(cString: $0) } ?? ""
        let words: [TimedWord] = try (0..<transcribe_n_words(session)).compactMap { index in
            guard timed else { return nil }
            var word = transcribe_word()
            transcribe_word_init(&word)
            try Self.check(transcribe_get_word(session, index, &word))
            guard let text = word.text else { return nil }
            return TimedWord(
                text: String(cString: text).trimmingCharacters(in: .whitespacesAndNewlines),
                midpointMilliseconds: Int((max(0, word.t0_ms) + max(0, word.t1_ms)) / 2)
            )
        }
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), words)
    }

    private static let silenceNativeLogs: Void = {
        // Native logs can include private vocabulary entries.
        transcribe_log_set({ _, _, _ in }, nil)
    }()

    private static func configureLogging() { _ = silenceNativeLogs }

    private static func check(_ status: transcribe_status) throws {
        guard status == TRANSCRIBE_OK else {
            let description = String(cString: transcribe_status_string(Int32(status.rawValue)))
            throw EngineError(message: "Parakeet: \(description)")
        }
    }

    private struct EngineError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}
