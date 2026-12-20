// SPDX-License-Identifier: MIT

import CryptoKit
import Foundation

struct SpeechModel: Equatable, Sendable {
    static let recognition = SpeechModel(
        name: "parakeet-tdt-0.6b-v2-Q5_K_M.gguf", tag: "speech-model-v1",
        bytes: 539_012_608, digest: "dfa904520b95451599683613fea47766c378c5fdf5d8cddf48151226b6eaec85"
    )
    static let cleanup = SpeechModel(
        name: "utter-cleanup-v2-q4_k_m.gguf", tag: "cleanup-model-v2",
        bytes: 396_704_608, digest: "0d6c9e0b22b1d1f619b915d80d13bcd249549257526e39f93374c865d1fd3f90"
    )

    private let name: String
    private let tag: String
    private let bytes: Int64
    private let digest: String

    private var release: URL {
        URL(string: "https://github.com/Stroiko/utter/releases/download/\(tag)/\(name)")!
    }

    var file: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent("Babble/Models", isDirectory: true)
            .appendingPathComponent(name, isDirectory: false)
    }

    var isInstalled: Bool {
        hasExpectedSize(file)
    }

    func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        let manager = FileManager.default
        let staging = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: staging) }

        let temporary = staging.appendingPathComponent(name)
        let (completion, continuation) = AsyncThrowingStream<Void, Error>.makeStream()
        let delegate = DownloadProgress(file: temporary, total: bytes, report: progress, completion: continuation)
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        session.downloadTask(with: release).resume()
        for try await _ in completion {}
        try Task.checkCancellation()
        guard hasExpectedSize(temporary), try checksum(temporary) == digest else {
            throw DownloadError.invalidModel
        }
        try Task.checkCancellation()

        let destination = file
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if manager.fileExists(atPath: destination.path) {
            _ = try manager.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try manager.moveItem(at: temporary, to: destination)
        }
    }

    private func hasExpectedSize(_ file: URL) -> Bool {
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]) else { return false }
        return values.isRegularFile == true && values.fileSize.map(Int64.init) == bytes
    }

    private func checksum(_ file: URL) throws -> String {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var hash = SHA256()
        while let chunk = try input.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation()
            hash.update(data: chunk)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private final class DownloadProgress: NSObject, URLSessionDownloadDelegate {
        let file: URL
        let total: Int64
        let report: @Sendable (Double) -> Void
        let completion: AsyncThrowingStream<Void, Error>.Continuation

        init(file: URL, total: Int64, report: @escaping @Sendable (Double) -> Void,
             completion: AsyncThrowingStream<Void, Error>.Continuation) {
            self.file = file
            self.total = total
            self.report = report
            self.completion = completion
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didFinishDownloadingTo location: URL) {
            guard let http = downloadTask.response as? HTTPURLResponse, http.statusCode == 200 else {
                completion.finish(throwing: URLError(.badServerResponse))
                return
            }
            do {
                try FileManager.default.moveItem(at: location, to: file)
                report(1)
                completion.finish()
            } catch {
                completion.finish(throwing: error)
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let error { completion.finish(throwing: error) }
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                        totalBytesExpectedToWrite: Int64) {
            report(min(1, Double(totalBytesWritten) / Double(total)))
        }
    }

    private enum DownloadError: LocalizedError {
        case invalidModel
        var errorDescription: String? { "The downloaded speech model failed verification." }
    }
}
