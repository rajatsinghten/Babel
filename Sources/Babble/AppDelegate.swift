// SPDX-License-Identifier: MIT

import AppKit
import BabbleCore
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
    private let formattingItem = NSMenuItem(title: "Smart Formatting", action: nil, keyEquivalent: "")
    private let formattingMenu = NSMenu()
    private var formattingModeItems: [FormattingMode: NSMenuItem] = [:]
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
            permissionSetup.show(welcome: true)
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
        for item in [cancelItem, copyItem, cleanupItem] { item.target = self }
        formattingMenu.autoenablesItems = false
        for mode in FormattingMode.allCases {
            let item = NSMenuItem(title: mode.menuTitle, action: #selector(selectFormattingMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            formattingModeItems[mode] = item
            formattingMenu.addItem(item)
        }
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

    @objc private func selectFormattingMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = FormattingMode(rawValue: raw) else { return }
        service.setFormattingMode(mode)
    }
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
            window.styleForBabble("Dictation Library")
            window.center()
            libraryWindow = window
        }
        NSApp.activate()
        libraryWindow?.makeKeyAndOrderFront(nil)
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Babble")
            image?.isTemplate = true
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
        if let formattingUnavailable {
            if service.formattingMode == .off {
                formattingItem.title = formattingUnavailable
                formattingItem.submenu = nil
                formattingItem.isEnabled = false
            } else {
                formattingItem.title = "Smart Formatting"
                formattingItem.submenu = formattingMenu
                formattingItem.isEnabled = !service.isBusy
                for (mode, item) in formattingModeItems {
                    item.state = service.formattingMode == mode ? .on : .off
                    item.isEnabled = mode == .off && !service.isBusy
                }
            }
        } else {
            formattingItem.title = "Smart Formatting"
            formattingItem.submenu = formattingMenu
            formattingItem.isEnabled = !service.isBusy
            for (mode, item) in formattingModeItems {
                item.state = service.formattingMode == mode ? .on : .off
                item.isEnabled = !service.isBusy
            }
        }
        cleanupItem.isEnabled = !service.isBusy
        cancelItem.isHidden = !service.canCancel
        startItem.isHidden = service.state == .listening
        startItem.isEnabled = !service.isBusy
        stopItem.isHidden = service.state != .listening
        copyItem.isEnabled = !service.latestTranscript.isEmpty
    }

    func menuWillOpen(_ menu: NSMenu) {
        cleanupItem.isHidden = previousModelDownloads.isEmpty
        cleanupItem.isEnabled = !service.isBusy
    }
}
