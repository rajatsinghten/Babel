// SPDX-License-Identifier: MIT

import AppKit
import ApplicationServices
import AVFoundation

final class Permissions {
    static let shared = Permissions()

    private init() {}

    var microphoneStatus: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }
    var hasPasteAccess: Bool { AXIsProcessTrusted() }

    var pasteInstructions: String {
        if #available(macOS 27.3, *) {
            return "In System & App Protection Override, add Babble and choose your apps. Include TextEdit to test paste."
        }
        return "In Privacy & Security → Accessibility, enable Babble. Use + to add it if needed."
    }

    func requestMicrophone(completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    func openMicrophoneSettings() { openPrivacySettings("Privacy_Microphone") }

    func openPasteSettings() {
        if #unavailable(macOS 27.3) {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        openPrivacySettings("Privacy_Accessibility")
    }

    private func openPrivacySettings(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}
