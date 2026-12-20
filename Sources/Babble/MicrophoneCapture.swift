// SPDX-License-Identifier: MIT

import AVFoundation
import Foundation

/// Audio tap and drain operations share a short critical section. Inference never holds this lock.
final class MicrophoneCapture {
    private let engine = AVAudioEngine()
    private var sink: PCMBuffer?

    func start() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: Double(DictationPieces.sampleRate), channels: 1),
              let converter = AVAudioConverter(from: format, to: mono) else {
            throw CaptureError.noInput
        }

        converter.downmix = true
        let sink = PCMBuffer(converter: converter, outputFormat: mono)
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { buffer, _ in
            sink.append(buffer)
        }
        self.sink = sink
        do {
            engine.prepare()
            try engine.start()
        } catch {
            _ = stop()
            throw error
        }
    }

    func drain() throws -> [Float] { try sink?.drain().get() ?? [] }

    func stop() -> Result<[Float], Error> {
        guard let sink else { return .success([]) }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.sink = nil
        return sink.drain(finishing: true)
    }

    private enum CaptureError: LocalizedError {
        case noInput, conversion
        var errorDescription: String? {
            switch self {
            case .noInput: "No usable microphone input is available."
            case .conversion: "Babble could not convert the microphone audio."
            }
        }
    }

    private final class PCMBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private let converter: AVAudioConverter
        private let outputFormat: AVAudioFormat
        private var samples: [Float] = []
        private var failure: Error?
        private var closed = false

        init(converter: AVAudioConverter, outputFormat: AVAudioFormat) {
            self.converter = converter
            self.outputFormat = outputFormat
        }

        func append(_ buffer: AVAudioPCMBuffer) {
            lock.lock()
            defer { lock.unlock() }
            guard !closed, failure == nil else { return }
            convert(buffer)
        }

        func drain(finishing: Bool = false) -> Result<[Float], Error> {
            lock.lock()
            defer { lock.unlock() }
            if finishing {
                closed = true
                if failure == nil { convert(nil) }
            }
            if let failure { return .failure(failure) }
            let ready = samples
            samples = []
            return .success(ready)
        }

        private func convert(_ input: AVAudioPCMBuffer?) {
            let ratio = outputFormat.sampleRate / converter.inputFormat.sampleRate
            let capacity = AVAudioFrameCount(ceil(Double(input?.frameLength ?? 0) * ratio)) + 256
            guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else {
                failure = CaptureError.conversion
                return
            }
            var pending = input
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { _, status in
                if let buffer = pending {
                    pending = nil
                    status.pointee = .haveData
                    return buffer
                }
                status.pointee = input == nil ? .endOfStream : .noDataNow
                return nil
            }
            guard status != .error, let channel = output.floatChannelData?[0] else {
                failure = error ?? CaptureError.conversion
                return
            }
            samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
        }
    }
}
