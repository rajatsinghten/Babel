// SPDX-License-Identifier: MIT

import AppKit
import ApplicationServices

struct DictationTarget {
    let pid: pid_t
    let isSuitableForFormatting: Bool
    private let focusedElement: AXUIElement?

    init?() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let terminalBundleIDs = [
            "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
            "com.mitchellh.ghostty", "org.alacritty", "net.kovidgoyal.kitty", "com.github.wez.wezterm"
        ]
        isSuitableForFormatting = !terminalBundleIDs.contains(app.bundleIdentifier ?? "")
        pid = app.processIdentifier
        focusedElement = Self.focusedElement(in: pid)
    }

    var canPaste: Bool {
        guard AXIsProcessTrusted(),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let focusedElement, let current = Self.focusedElement(in: pid),
              CFEqual(focusedElement, current) else { return false }
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(current, kAXSubroleAttribute as CFString, &subrole)
        return (subrole as? String) != (kAXSecureTextFieldSubrole as String)
    }

    func focusedValueEquals(_ text: String) -> Bool {
        guard canPaste, let focusedElement else { return false }
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(focusedElement, kAXValueAttribute as CFString, &value)
        return value as? String == text
    }

    private static func focusedElement(in pid: pid_t) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        // The AX API erases the type. Verify the CF type ID before casting it back.
        return (value as! AXUIElement)
    }
}
