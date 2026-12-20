// SPDX-License-Identifier: MIT
// The prompt and request settings are from Utter (MIT, Copyright (c) 2026 Stroiko).

import Foundation

/// Keeps Utter's cleanup model warm on a private Unix-domain socket.
final class SmartFormatting {
    private static let systemPrompt =
        "Format this dictation. Add quotation marks, list layout and self-corrections where needed; otherwise return it unchanged."

    private let queue = DispatchQueue(label: "com.babble.formatting", qos: .userInitiated)
    private var server: Process?
    private var directory: URL?

    func prepare() {
        queue.async { try? self.start() }
    }

    func stop() {
        queue.sync { stopServer() }
    }

    func format(_ text: String) -> String {
        guard !text.isEmpty, text.count <= 1_200 else { return text }
        return queue.sync {
            guard let answer = request(text), Self.preservesWords(answer, from: text) else { return text }
            return answer
        }
    }

    private func start() throws {
        guard server?.isRunning != true else { return }
        stopServer()

        // Darwin socket paths are limited to 103 bytes. mkdtemp also makes this
        // directory accessible only to the running user's account.
        var template = Array("/tmp/babble-format.XXXXXX".utf8CString)
        let path = template.withUnsafeMutableBufferPointer { buffer in
            mkdtemp(buffer.baseAddress).map { String(cString: $0) }
        }
        guard let path else { throw CocoaError(.fileWriteUnknown) }

        let directory = URL(fileURLWithPath: path, isDirectory: true)
        self.directory = directory
        let process = Process()
        process.executableURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/llama/llama-server")
        process.arguments = [
            "-m", SpeechModel.cleanup.file.path, "--host", directory.appendingPathComponent("local.sock").path,
            "--no-slots", "--no-ui", "--jinja", "--reasoning", "off",
            "--temp", "0", "-c", "2048", "-np", "1"
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            server = process
        } catch {
            stopServer()
            throw error
        }
    }

    private func stopServer() {
        if let server, server.isRunning { server.terminate() }
        server = nil
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
    }

    private func request(_ text: String) -> String? {
        guard server?.isRunning == true,
              let socket = directory?.appendingPathComponent("local.sock") else { return nil }
        let payload: [String: Any] = [
            "messages": [
                ["role": "system", "content": Self.systemPrompt],
                ["role": "user", "content": text]
            ],
            "temperature": 0, "max_tokens": min(512, max(16, (text.count / 3 + 16) * 2)),
            "cache_prompt": true
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }

        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        process.arguments = [
            "--disable", "--silent", "--fail", "--max-time", "1.5", "--noproxy", "*",
            "--unix-socket", socket.path, "--header", "Content-Type: application/json",
            "--data-binary", "@-", "http://localhost/v1/chat/completions"
        ]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            try? input.fileHandleForWriting.write(contentsOf: data)
            try input.fileHandleForWriting.close()
            let response = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let choice = try JSONDecoder().decode(Reply.self, from: response).choices.first,
                  choice.finish_reason == "stop" else { return nil }
            let content = choice.message.content
                .replacingOccurrences(of: "(?s)<think>.*?</think>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return content.isEmpty ? nil : content
        } catch {
            return nil
        }
    }

    /// Allow punctuation and layout adjustments, while protecting words and numeric values.
    private static func preservesWords(_ output: String, from input: String) -> Bool {
        func words(_ text: String) -> [String] {
            let normalized = text.precomposedStringWithCanonicalMapping
                .replacingOccurrences(of: "’", with: "'")
                .lowercased()
            return normalized.matches(of: #/[+−-]?\p{Sc}?[\p{N}]+(?:[.:,/][\p{N}]+)*%?|[\p{L}\p{M}\p{N}]+(?:['-][\p{L}\p{M}\p{N}]+)*/#).map {
                String($0.output)
            }
        }
        return words(input) == words(output)
    }

    private struct Reply: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message
            let finish_reason: String
        }
        let choices: [Choice]
    }
}
