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

    @Published var welcome = false
    private var window: NSWindow?
    private let permissions = Permissions.shared

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh), name: NSApplication.didBecomeActiveNotification, object: nil
        )
    }

    func show(welcome: Bool = false) {
        self.welcome = welcome
        refresh()
        if window == nil {
            let controller = NSHostingController(rootView: PermissionSetupView(setup: self))
            let window = NSWindow(contentViewController: controller)
            window.styleForBabble("Babble Setup")
            window.styleMask.remove(.resizable)
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func finish() {
        UserDefaults.standard.set(true, forKey: "didShowPermissionSetup")
        window?.close()
    }

    @objc private func refresh() {
        microphone = permissions.microphoneStatus
        let access = permissions.hasPasteAccess
        if hasPasteAccess != access { testResult = nil }
        hasPasteAccess = access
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

struct PermissionSetupView: View {
    @ObservedObject var setup: PermissionSetup

    var body: some View {
        VStack(spacing: 0) {
            if setup.welcome {
                welcome
            } else {
                permissions
            }
            HStack(spacing: 6) {
                ForEach(0..<2) { index in
                    Circle()
                        .fill(.primary.opacity(index == (setup.welcome ? 0 : 1) ? 0.85 : 0.18))
                        .frame(width: 6, height: 6)
                }
                Spacer()
                if !setup.welcome {
                    Button("Back") { setup.welcome = true }
                        .disabled(setup.testing)
                }
                Button(setup.welcome ? "Continue" : "Done") {
                    if setup.welcome { setup.welcome = false } else { setup.finish() }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(setup.testing)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 36)
        .padding(.bottom, 30)
        .frame(width: 540, height: 420)
    }

    private var welcome: some View {
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.speechToTextShortcut, fallback: .speechToTextDefault)
        let heights: [CGFloat] = [5, 9, 17, 10, 24, 42, 29, 14, 25, 55, 72, 46, 20, 12, 31, 44, 20, 12, 18, 9, 5]
        return VStack(spacing: 16) {
            HStack(spacing: 5) {
                ForEach(heights.indices, id: \.self) { index in
                    Capsule().frame(width: 4, height: heights[index])
                }
            }
            .foregroundStyle(.linearGradient(colors: [.indigo, .purple, .pink],
                                             startPoint: .leading, endPoint: .trailing))
            .accessibilityHidden(true)
            .padding(.bottom, 12)
            Text("Welcome to Babble")
                .font(.system(size: 32, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Hold **\(shortcut.displayString)** and speak. Release to insert your words at the cursor.")
                .font(.title3)
                .multilineTextAlignment(.center)
                .frame(width: 320)
            Text("Your audio stays on this Mac.")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Permissions").babbleHeading()
            row("Microphone", icon: "mic", detail: "Captures your voice. If prompted, allow Speech Recognition to transcribe it.") {
                if setup.microphone == .authorized {
                    Label("Allowed", systemImage: "checkmark").foregroundStyle(.secondary)
                } else {
                    Button(setup.microphone == .notDetermined ? "Allow" : "Settings…",
                           action: setup.setUpMicrophone)
                }
            }
            Divider()
            row("Automatic paste · Optional", icon: "clipboard",
                detail: "Inserts text at the cursor. Without access, you can copy it manually.") {
                Button("Settings…", action: setup.setUpPaste)
            }
            Text(Permissions.shared.pasteInstructions)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button(setup.testing ? "Testing…" : "Test Paste in TextEdit", action: setup.testPaste)
                    .disabled(setup.testing)
                if let result = setup.testResult {
                    Text(result.message).font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                } else if setup.hasPasteAccess {
                    Label("Access detected", systemImage: "checkmark").foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.top, 16)
    }

    private func row<Control: View>(_ title: String, icon: String, detail: String,
                                    @ViewBuilder control: () -> Control) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title2).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            control().accessibilityHint(title)
        }
    }
}
