// SPDX-License-Identifier: MIT

import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private let hintItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let startItem = NSMenuItem(title: "Start Dictation", action: #selector(startDictation), keyEquivalent: "")
    private let stopItem = NSMenuItem(title: "Stop Dictation", action: #selector(stopDictation), keyEquivalent: "")
    private let changeShortcutItem = NSMenuItem(title: "Change Shortcut…", action: #selector(changeShortcut), keyEquivalent: "")
    private let showInMenuBarItem = NSMenuItem(title: "Show in Menu Bar", action: #selector(toggleMenuBarIcon), keyEquivalent: "")
    private let cleanupItem = NSMenuItem(
        title: "Move Previous Model Downloads to Trash",
        action: #selector(trashPreviousModels),
        keyEquivalent: ""
    )
    private let cancelItem = NSMenuItem(title: "Cancel", action: #selector(cancel), keyEquivalent: "")
    private let formattingItem = NSMenuItem(title: "", action: #selector(toggleFormatting), keyEquivalent: "")
    private let copyItem = NSMenuItem(title: "Copy Last Transcript", action: #selector(copyLast), keyEquivalent: "")
    private lazy var permissionSetup = PermissionSetup()
    private var libraryWindow: NSWindow?
    private var modelObserver: AnyCancellable?
    private let service = SpeechToTextService.shared
    private var shortcutRecorder: ShortcutRecorderWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        Defaults.register()
        service.syncWithPreferences()
        configureMenu()
        applyMenuBarIconVisibility()
        modelObserver = service.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.menuNeedsUpdate(self.menu)
            }
        }
        if !UserDefaults.standard.bool(forKey: "didShowPermissionSetup") {
            UserDefaults.standard.set(true, forKey: "didShowPermissionSetup")
            permissionSetup.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        service.suspend()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if UserDefaults.standard.bool(forKey: DefaultsKey.menuBarIconHidden) {
            UserDefaults.standard.set(false, forKey: DefaultsKey.menuBarIconHidden)
            applyMenuBarIconVisibility()
        }
        return true
    }

    private func configureMenu() {
        menu.delegate = self
        menu.autoenablesItems = false
        for item in [cancelItem, copyItem, formattingItem, cleanupItem] { item.target = self }
        hintItem.isEnabled = false
        startItem.target = self
        stopItem.target = self
        changeShortcutItem.target = self
        showInMenuBarItem.target = self

        menu.addItem(hintItem)
        menu.addItem(.separator())
        menu.addItem(cancelItem)
        menu.addItem(startItem)
        menu.addItem(stopItem)
        menu.addItem(.separator())
        menu.addItem(copyItem)
        menu.addItem(formattingItem)
        menu.addItem(cleanupItem)
        menu.addItem(makeItem("Dictation Library…", action: #selector(showLibrary)))
        menu.addItem(makeItem("Permissions & Paste Test…", action: #selector(showPermissionSetup)))
        menu.addItem(.separator())
        menu.addItem(changeShortcutItem)
        menu.addItem(showInMenuBarItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Babble", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func toggleFormatting() { service.toggleFormatting() }
    @objc private func cancel() { service.cancel() }
    @objc private func copyLast() { TranscriptCopyPanel.copy(service.latestTranscript) }
    @objc private func showPermissionSetup() { permissionSetup.show() }

    private var previousModelDownloads: [URL] {
        let directory = URL.applicationSupportDirectory.appendingPathComponent("Babble/Models", isDirectory: true)
        return ["parakeet-tdt-0.6b-v2-Q5_K_M.gguf", "utter-cleanup-v2-q4_k_m.gguf"]
            .map { directory.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    @objc private func trashPreviousModels() {
        var errors: [String] = []
        for file in previousModelDownloads {
            do {
                try FileManager.default.trashItem(at: file, resultingItemURL: nil)
            } catch {
                errors.append("\(file.lastPathComponent) — \(error.localizedDescription)")
            }
        }
        if !errors.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Some previous model downloads could not be moved"
            alert.informativeText = errors.joined(separator: "\n")
            alert.runModal()
        }
    }

    @objc private func showLibrary() {
        if libraryWindow == nil {
            let controller = NSHostingController(rootView: DictationLibraryView(library: .shared))
            let window = NSWindow(contentViewController: controller)
            window.title = "Dictation Library"
            window.isReleasedWhenClosed = false
            window.center()
            libraryWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        libraryWindow?.makeKeyAndOrderFront(nil)
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let asset = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
                .flatMap { NSImage(contentsOf: $0) }
            if let asset { asset.size = NSSize(width: 23, height: 23) }
            let image = asset ?? NSImage(systemSymbolName: "waveform", accessibilityDescription: "Babble")
            image?.accessibilityDescription = "Babble"
            image?.isTemplate = asset == nil
            button.image = image
        }
        item.menu = menu
        return item
    }

    private func applyMenuBarIconVisibility() {
        let hidden = UserDefaults.standard.bool(forKey: DefaultsKey.menuBarIconHidden)
        if hidden {
            if let statusItem {
                NSStatusBar.system.removeStatusItem(statusItem)
                self.statusItem = nil
            }
        } else if statusItem == nil {
            statusItem = makeStatusItem()
        }
    }

    @objc private func startDictation() {
        service.start()
    }

    @objc private func stopDictation() {
        service.finish()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func toggleMenuBarIcon() {
        let hidden = UserDefaults.standard.bool(forKey: DefaultsKey.menuBarIconHidden)
        UserDefaults.standard.set(!hidden, forKey: DefaultsKey.menuBarIconHidden)
        applyMenuBarIconVisibility()
    }

    @objc private func changeShortcut() {
        if let recorder = shortcutRecorder {
            recorder.present()
            return
        }
        let current = GlobalShortcut.saved(for: DefaultsKey.speechToTextShortcut,
                                            fallback: .speechToTextDefault)
        let recorder = ShortcutRecorderWindowController(current: current)
        recorder.onRecord = { [weak self] shortcut in
            UserDefaults.standard.set(shortcut.storageValue,
                                      forKey: DefaultsKey.speechToTextShortcut)
            self?.service.syncWithPreferences()
        }
        recorder.onClose = { [weak self] in
            self?.shortcutRecorder = nil
        }
        shortcutRecorder = recorder
        recorder.present()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.speechToTextShortcut,
                                            fallback: .speechToTextDefault)
        if let message = service.statusMessage {
            hintItem.title = message
        } else if service.shortcutRegistrationFailed {
            hintItem.title = "Shortcut unavailable. Choose another shortcut."
        } else {
            hintItem.title = "Hold \(shortcut.displayString) to dictate."
        }
        showInMenuBarItem.state = UserDefaults.standard.bool(forKey: DefaultsKey.menuBarIconHidden) ? .off : .on
        let formattingUnavailable = SmartFormatting.unavailableMessage
        formattingItem.title = formattingUnavailable ?? "Smart Formatting"
        formattingItem.state = service.formattingEnabled && formattingUnavailable == nil ? .on : .off
        formattingItem.isEnabled = formattingUnavailable == nil && !service.isBusy
        cleanupItem.isHidden = previousModelDownloads.isEmpty
        cleanupItem.isEnabled = !service.isBusy
        cancelItem.isHidden = !service.canCancel
        startItem.isEnabled = !service.isBusy
        stopItem.isEnabled = service.state == .listening
        copyItem.isEnabled = !service.latestTranscript.isEmpty
    }
}
