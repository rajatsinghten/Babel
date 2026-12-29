// SPDX-License-Identifier: MIT

import AppKit
import ApplicationServices
import BabbleCore
import os

struct DictationTarget {
    private static let logger = Logger(subsystem: "com.babble.app", category: "paste")
    private static let manualAccessibilityAttribute = "AXManualAccessibility" as CFString

    let pid: pid_t
    let bundleIdentifier: String
    let isTerminal: Bool
    private let focusedElement: AXUIElement?
    private let focusedElementError: AXError
    private let focusedWindow: AXUIElement?

    init?() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        bundleIdentifier = app.bundleIdentifier ?? "unknown"
        isTerminal = DictationLibraryLogic.isTerminalBundleID(app.bundleIdentifier)
        pid = app.processIdentifier
        let initial = Self.focusedElement(
            in: pid,
            bundleIdentifier: bundleIdentifier,
            phase: "start",
            enableManualAccessibility: true
        )
        focusedElement = initial.element
        focusedElementError = initial.error
        focusedWindow = initial.error == .noValue
            ? Self.elementAttribute(
                kAXFocusedWindowAttribute as CFString,
                in: pid,
                bundleIdentifier: bundleIdentifier,
                phase: "start-window"
            ).element
            : nil
    }

    var canPaste: Bool {
        guard AXIsProcessTrusted() else {
            Self.logger.notice("Paste blocked for \(bundleIdentifier, privacy: .public): AX not trusted")
            return false
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            Self.logger.notice("Paste blocked for \(bundleIdentifier, privacy: .public): frontmost app changed")
            return false
        }
        let current = Self.focusedElement(
            in: pid,
            bundleIdentifier: bundleIdentifier,
            phase: "deliver",
            enableManualAccessibility: false
        )
        if let focusedElement {
            guard let currentElement = current.element else { return false }
            guard CFEqual(focusedElement, currentElement) else {
                Self.logger.notice("Paste blocked for \(bundleIdentifier, privacy: .public): focused element changed")
                return false
            }
            return !Self.isSecureTextField(currentElement, bundleIdentifier: bundleIdentifier)
        }

        // Chromium/Electron apps can report kAXErrorNoValue (-25212) before or even after
        // AXManualAccessibility is enabled. Never widen this beyond .noValue.
        guard focusedElementError == .noValue else {
            Self.logger.notice("Paste blocked for \(bundleIdentifier, privacy: .public): start AXError \(focusedElementError.rawValue)")
            return false
        }
        guard let focusedWindow else {
            Self.logger.notice("Paste blocked for \(bundleIdentifier, privacy: .public): no focused window at start")
            return false
        }
        if let currentElement = current.element {
            guard Self.matchesFocusedWindow(focusedWindow, in: pid, bundleIdentifier: bundleIdentifier) else {
                return false
            }
            return !Self.isSecureTextField(currentElement, bundleIdentifier: bundleIdentifier)
        }
        guard current.error == .noValue else {
            Self.logger.notice("Paste blocked for \(bundleIdentifier, privacy: .public): deliver AXError \(current.error.rawValue)")
            return false
        }
        guard Self.matchesFocusedWindow(focusedWindow, in: pid, bundleIdentifier: bundleIdentifier) else {
            return false
        }
        Self.logger.debug("Paste allowed via focused-window fallback for \(bundleIdentifier, privacy: .public)")
        return true
    }

    func focusedValueEquals(_ text: String) -> Bool {
        guard canPaste, let focusedElement else { return false }
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(focusedElement, kAXValueAttribute as CFString, &value)
        return value as? String == text
    }

    private static func isSecureTextField(_ element: AXUIElement, bundleIdentifier: String) -> Bool {
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        let isSecure = (subrole as? String) == (kAXSecureTextFieldSubrole as String)
        if isSecure {
            logger.notice("Paste blocked for \(bundleIdentifier, privacy: .public): secure text field")
        }
        return isSecure
    }

    private static func matchesFocusedWindow(_ expected: AXUIElement, in pid: pid_t, bundleIdentifier: String) -> Bool {
        let current = elementAttribute(
            kAXFocusedWindowAttribute as CFString,
            in: pid,
            bundleIdentifier: bundleIdentifier,
            phase: "deliver-window"
        )
        guard let window = current.element, CFEqual(expected, window) else {
            logger.notice("Paste blocked for \(bundleIdentifier, privacy: .public): focused window unavailable or changed")
            return false
        }
        return true
    }

    private static func focusedElement(
        in pid: pid_t,
        bundleIdentifier: String,
        phase: String,
        enableManualAccessibility: Bool
    ) -> (element: AXUIElement?, error: AXError) {
        let result = elementAttribute(
            kAXFocusedUIElementAttribute as CFString,
            in: pid,
            bundleIdentifier: bundleIdentifier,
            phase: phase
        )
        guard result.element == nil, result.error == .noValue, enableManualAccessibility else {
            return result
        }
        let app = AXUIElementCreateApplication(pid)
        let enableError = AXUIElementSetAttributeValue(app, manualAccessibilityAttribute, kCFBooleanTrue)
        if enableError == .success {
            logger.debug("Enabled AXManualAccessibility for \(bundleIdentifier, privacy: .public)")
        } else {
            logger.debug("AXManualAccessibility unavailable for \(bundleIdentifier, privacy: .public): AXError \(enableError.rawValue)")
        }
        guard enableError == .success else { return result }
        return elementAttribute(
            kAXFocusedUIElementAttribute as CFString,
            in: pid,
            bundleIdentifier: bundleIdentifier,
            phase: "\(phase)-retry"
        )
    }

    private static func elementAttribute(
        _ attribute: CFString,
        in pid: pid_t,
        bundleIdentifier: String,
        phase: String
    ) -> (element: AXUIElement?, error: AXError) {
        guard AXIsProcessTrusted() else { return (nil, .apiDisabled) }
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(app, attribute, &value)
        guard error == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            let returnedError: AXError = error == .success ? .failure : error
            logger.debug("Attribute invalid or unavailable for \(bundleIdentifier, privacy: .public) at \(phase, privacy: .public): AXError \(returnedError.rawValue)")
            return (nil, returnedError)
        }
        // The AX API erases the type. Verify the CF type ID before casting it back.
        return ((value as! AXUIElement), .success)
    }
}
