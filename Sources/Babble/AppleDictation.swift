// SPDX-License-Identifier: MIT

import AVFoundation
import CoreMedia
import Speech

@MainActor
struct AppleDictation {
    let maximumDuration: TimeInterval
    private let capture: MicrophoneCapture
    private let complete: () async throws -> String
    private let stopRecognition: () -> Void

    static func start(locale: Locale, vocabulary: [String], shouldRecord: () -> Bool) async throws -> Self {
        if #available(macOS 26.0, *), SpeechTranscriber.isAvailable,
           let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            let prepared = try await prepareAnalyzer(locale: supported, vocabulary: vocabulary)
            try Task.checkCancellation()
            guard shouldRecord() else {
                await prepared.analyzer.cancelAndFinishNow()
                throw CancellationError()
            }
            return try startAnalyzer(prepared)
        }

        guard let recognizer = SFSpeechRecognizer(locale: locale),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw DictationError.unavailable(locale)
        }
        let authorized = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        try Task.checkCancellation()
        guard authorized else { throw DictationError.permission }
        guard shouldRecord() else { throw CancellationError() }
        return try startLegacy(recognizer, vocabulary: vocabulary)
    }

    func finish() async throws -> String {
        do {
            try capture.stop()
            return try await complete().trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            stopRecognition()
            throw error
        }
    }

    func cancel() {
        try? capture.stop()
        stopRecognition()
    }

    @available(macOS 26.0, *)
    private static func prepareAnalyzer(locale: Locale, vocabulary: [String]) async throws -> Analyzer {
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw DictationError.unavailable(locale)
        }
        let analyzer = SpeechAnalyzer(
            modules: [transcriber], options: .init(priority: .userInitiated, modelRetention: .lingering)
        )
        if !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings = [.general: vocabulary]
            try await analyzer.setContext(context)
        }
        try await analyzer.prepareToAnalyze(in: format)
        return Analyzer(analyzer: analyzer, transcriber: transcriber, format: format, locale: locale)
    }

    @available(macOS 26.0, *)
    private struct Analyzer {
        let analyzer: SpeechAnalyzer
        let transcriber: SpeechTranscriber
        let format: AVAudioFormat
        let locale: Locale

        func transcribe(_ input: AsyncStream<AnalyzerInput>) async throws -> String {
            async let transcript = collectResults()
            do {
                if let last = try await analyzer.analyzeSequence(input) {
                    try await analyzer.finalizeAndFinish(through: last)
                } else {
                    await analyzer.cancelAndFinishNow()
                }
                return try await transcript
            } catch {
                await analyzer.cancelAndFinishNow()
                throw error
            }
        }

        private func collectResults() async throws -> String {
            var segments: [(CMTime, String)] = []
            for try await result in transcriber.results where result.isFinal {
                let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { segments.append((result.range.start, text)) }
            }
            let language = locale.language.languageCode?.identifier
            let separator = ["ja", "zh", "th", "km", "lo", "my"].contains(language ?? "") ? "" : " "
            return segments.sorted { $0.0 < $1.0 }.map(\.1).joined(separator: separator)
        }
    }

    @available(macOS 26.0, *)
    private static func startAnalyzer(_ speech: Analyzer) throws -> Self {
        let capture = MicrophoneCapture()
        let (audio, input) = AsyncStream<AnalyzerInput>.makeStream()
        let task = Task { try await speech.transcribe(audio) }
        let cancel = {
            input.finish()
            task.cancel()
            Task { await speech.analyzer.cancelAndFinishNow() }
        }
        do {
            try capture.start(format: speech.format) { input.yield(AnalyzerInput(buffer: $0)) }
        } catch {
            cancel()
            throw error
        }
        return Self(maximumDuration: 300, capture: capture, complete: {
            input.finish()
            return try await task.value
        }, stopRecognition: cancel)
    }

    private static func startLegacy(_ recognizer: SFSpeechRecognizer, vocabulary: [String]) throws -> Self {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.addsPunctuation = true
        request.contextualStrings = vocabulary
        let (results, output) = AsyncThrowingStream<String, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let recognition = recognizer.recognitionTask(with: request) { result, error in
            if let result {
                let text = result.bestTranscription.formattedString
                if !text.isEmpty { output.yield(text) }
                if result.isFinal {
                    output.finish()
                    return
                }
            }
            if let error { output.finish(throwing: error) }
        }
        let capture = MicrophoneCapture()
        let cancel = {
            withExtendedLifetime(recognizer) { recognition.cancel() }
            output.finish()
        }
        do {
            try capture.start { request.append($0) }
        } catch {
            cancel()
            throw error
        }

        // Leave room for the legacy recognizer's per-request time limit.
        return Self(maximumDuration: 50, capture: capture, complete: {
            request.endAudio()
            let deadline = Task {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                output.finish()
            }
            defer {
                deadline.cancel()
                cancel()
            }

            var best = ""
            do {
                for try await text in results { best = text }
            } catch {
                if best.isEmpty { throw error }
            }
            return best
        }, stopRecognition: cancel)
    }

    private enum DictationError: LocalizedError {
        case unavailable(Locale), permission

        var errorDescription: String? {
            switch self {
            case .unavailable(let locale):
                "Apple’s on-device speech recognition is unavailable for \(locale.localizedString(forIdentifier: locale.identifier) ?? locale.identifier)."
            case .permission:
                "Allow Speech Recognition for Babble in Privacy & Security to dictate on this Mac."
            }
        }
    }
}
