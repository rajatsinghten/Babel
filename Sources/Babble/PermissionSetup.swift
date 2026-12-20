// SPDX-License-Identifier: MIT

import AppKit
import AVFoundation
import SwiftUI

@MainActor
final class PermissionSetup: NSObject, ObservableObject {
    @Published private(set) var microphone = Permissions.shared.microphoneStatus
    @Published private(set) var hasPasteAccess = Permissions.shared.hasPasteAccess
    @Published private(set) var testing = false
    @Published private(set) var testResult: PasteTest.Result?

    private var window: NSWindow?
    private let permissions = Permissions.shared

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh), name: NSApplication.didBecomeActiveNotification, object: nil
        )
    }

    func show() {
        refresh()
        if window == nil {
            let controller = NSHostingController(rootView: PermissionSetupView(setup: self))
            let window = NSWindow(contentViewController: controller)
            window.title = "Babble Setup"
            window.isReleasedWhenClosed = false
            window.styleMask.remove(.resizable)
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }

    @objc private func refresh() {
        microphone = permissions.microphoneStatus
        hasPasteAccess = permissions.hasPasteAccess
    }

    func setUpMicrophone() {
        if microphone == .notDetermined {
            permissions.requestMicrophone { [weak self] _ in self?.refresh() }
        } else {
            permissions.openMicrophoneSettings()
        }
    }

    func setUpPaste() { permissions.openPasteSettings() }

    func testPaste() {
        guard !testing else { return }
        testing = true
        testResult = nil
        Task {
            testResult = await PasteTest.run()
            testing = false
            show()
        }
    }
}

private struct PermissionSetupView: View {
    @ObservedObject var setup: PermissionSetup

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Set up Babble").font(.title2.bold())

            permissionRow("Microphone", icon: "mic", status: microphoneStatus) {
                Text("Records your voice for on-device dictation.")
                if setup.microphone != .authorized {
                    Button(setup.microphone == .notDetermined ? "Allow Microphone…" : "Open Microphone Settings…") {
                        setup.setUpMicrophone()
                    }
                }
            }

            Divider()

            permissionRow("Automatic Paste", icon: "document.on.clipboard",
                          status: setup.hasPasteAccess ? "Access detected" : "Optional") {
                Text(Permissions.shared.pasteInstructions)
                HStack {
                    Button("Open Paste Settings…") { setup.setUpPaste() }
                    Button(setup.testing ? "Testing…" : "Test Paste in TextEdit") { setup.testPaste() }
                        .disabled(setup.testing)
                }
                if let result = setup.testResult {
                    Label(result.message, systemImage: result == .passed ? "checkmark.circle.fill" : "info.circle")
                        .foregroundStyle(result == .passed ? Color.green : Color.secondary)
                }
            }

            HStack {
                Spacer()
                Button("Done") { setup.close() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 490)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var microphoneStatus: String {
        switch setup.microphone {
        case .authorized: "Allowed"
        case .denied, .restricted: "Blocked"
        default: "Required"
        }
    }

    private func permissionRow<Content: View>(
        _ title: String, icon: String, status: String, @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(title).fontWeight(.semibold)
                    Spacer()
                    Text(status).font(.caption).foregroundStyle(.secondary)
                }
                content()
                    .font(.callout)
            }
        }
    }
}
