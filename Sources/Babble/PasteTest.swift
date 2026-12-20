// SPDX-License-Identifier: MIT

import AppKit
import ApplicationServices

/// Exercises the same transient paste as dictation in a newly created TextEdit document.
@MainActor
enum PasteTest {
    enum Result: Equatable {
        case passed, noAccess, targetUnavailable, unconfirmed

        var message: String {
            switch self {
            case .passed: "Paste verified in TextEdit."
            case .noAccess: "Allow Babble to control TextEdit in System Settings, then try again."
            case .targetUnavailable: "Babble couldn’t focus the test document. Open TextEdit and try again."
            case .unconfirmed: "Babble couldn’t confirm the sample was inserted. Check the TextEdit test document."
            }
        }
    }

    static func run() async -> Result {
        guard Permissions.shared.hasPasteAccess else { return .noAccess }
        let textEditID = "com.apple.TextEdit"
        guard let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: textEditID) else {
            return .targetUnavailable
        }

        let marker = String(UUID().uuidString.prefix(8))
        let title = "Babble Paste Test \(marker)"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(marker, isDirectory: true)
        let document = folder.appendingPathComponent("\(title).txt")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            try Data().write(to: document)
            _ = try await NSWorkspace.shared.open([document], withApplicationAt: editor, configuration: .init())
        } catch {
            return .targetUnavailable
        }

        for _ in 0..<20 {
            if let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == textEditID,
               isTestWindow(pid: app.processIdentifier, title: title),
               let target = DictationTarget(), target.pid == app.processIdentifier, target.canPaste {
                let sample = "Automatic paste works in Babble."
                let posted: Bool = await withCheckedContinuation { continuation in
                    let accepted = TransientPaste.shared.paste(
                        sample, target: target,
                        didPostShortcut: { continuation.resume(returning: true) },
                        didFail: { continuation.resume(returning: false) }
                    )
                    if !accepted { continuation.resume(returning: false) }
                }
                guard posted else { return .unconfirmed }
                for _ in 0..<6 {
                    guard isTestWindow(pid: target.pid, title: title) else { return .unconfirmed }
                    if target.focusedValueEquals(sample) { return .passed }
                    try? await Task.sleep(for: .milliseconds(150))
                }
                return .unconfirmed
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
        return .targetUnavailable
    }

    private static func isTestWindow(pid: pid_t, title: String) -> Bool {
        let application = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return false }
        let window = value as! AXUIElement
        var windowTitle: CFTypeRef?
        AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &windowTitle)
        return (windowTitle as? String)?.hasPrefix(title) == true
    }
}
