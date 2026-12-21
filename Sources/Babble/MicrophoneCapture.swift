// SPDX-License-Identifier: MIT

import AVFoundation

@MainActor
final class MicrophoneCapture {
    private let engine = AVAudioEngine()
    private var tap: AudioTap?

    func start(format output: AVAudioFormat? = nil, consume: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CaptureError.noInput }
        let tap = try AudioTap(input: format, output: output, consume: consume)
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { buffer, _ in tap.append(buffer) }
        self.tap = tap
        do {
            try engine.start()
        } catch {
            try? stop()
            throw error
        }
    }

    func stop() throws {
        guard let tap else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.tap = nil
        try tap.finish()
    }

    private enum CaptureError: LocalizedError {
        case noInput, conversion

        var errorDescription: String? {
            switch self {
            case .noInput: "No usable microphone input is available."
            case .conversion: "Babble couldn’t convert the microphone audio for Apple Speech."
            }
        }
    }

    private final class AudioTap: @unchecked Sendable {
        private let lock = NSLock()
        private let converter: AVAudioConverter?
        private let consume: @Sendable (AVAudioPCMBuffer) -> Void
        private var error: Error?
        private var closed = false

        init(input: AVAudioFormat, output: AVAudioFormat?, consume: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
            if let output {
                guard let converter = AVAudioConverter(from: input, to: output) else { throw CaptureError.conversion }
                converter.downmix = true
                self.converter = converter
            } else {
                // Legacy Speech consumes the tap's buffer synchronously.
                converter = nil
            }
            self.consume = consume
        }

        func append(_ buffer: AVAudioPCMBuffer) {
            lock.lock()
            defer { lock.unlock() }
            guard !closed, error == nil else { return }
            if let converter { convert(buffer, using: converter) } else { consume(buffer) }
        }

        func finish() throws {
            lock.lock()
            defer { lock.unlock() }
            closed = true
            if let converter, error == nil { convert(nil, using: converter) }
            if let error { throw error }
        }

        private func convert(_ input: AVAudioPCMBuffer?, using converter: AVAudioConverter) {
            let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
            let capacity = AVAudioFrameCount(ceil(Double(input?.frameLength ?? 0) * ratio)) + 256
            guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity) else {
                error = CaptureError.conversion
                return
            }
            var pending = input
            var conversionError: NSError?
            let status = converter.convert(to: output, error: &conversionError) { _, status in
                if let buffer = pending {
                    pending = nil
                    status.pointee = .haveData
                    return buffer
                }
                status.pointee = input == nil ? .endOfStream : .noDataNow
                return nil
            }
            if status == .error {
                error = conversionError ?? CaptureError.conversion
            } else if output.frameLength > 0 {
                consume(output)
            }
        }
    }
}
