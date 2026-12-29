// SPDX-License-Identifier: MIT

import BabbleCore
import Carbon.HIToolbox
import Foundation
import Testing

struct GlobalShortcutTests {
    @Test func `round trips valid shortcuts`() {
        let shortcuts: [GlobalShortcut] = [
            .speechToTextDefault,
            GlobalShortcut(keyCode: Int64(kVK_Space), modifiers: [.control, .option]),
            GlobalShortcut(keyCode: Int64(kVK_F5), modifiers: [.command]),
            GlobalShortcut(keyCode: Int64(kVK_LeftArrow), modifiers: [.option, .shift])
        ]
        for shortcut in shortcuts {
            #expect(GlobalShortcut(storageValue: shortcut.storageValue) == shortcut)
            #expect(shortcut.isValid)
        }
    }

    @Test(arguments: [
        "",
        "command",
        "command:abc",
        "command:-1",
        "command:4294967296",
        "command++shift:15",
        "hyper:15",
        "command+:15"
    ])
    func `rejects malformed storage strings`(_ value: String) {
        #expect(GlobalShortcut(storageValue: value) == nil)
    }

    @Test func `validates modifiers and printable keys`() {
        let shiftOnly = GlobalShortcut(keyCode: Int64(kVK_ANSI_R), modifiers: [.shift])
        let noModifier = GlobalShortcut(keyCode: Int64(kVK_ANSI_R), modifiers: [])
        let unknownKey = GlobalShortcut(keyCode: 999, modifiers: [.command])

        #expect(!shiftOnly.isValid)
        #expect(!noModifier.isValid)
        #expect(!unknownKey.isValid)
        #expect(GlobalShortcut.speechToTextDefault.isValid)
    }

    @Test func `saved falls back on missing or invalid stored value`() throws {
        let suite = "com.babble.tests.shortcut.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let fallback = GlobalShortcut.speechToTextDefault
        let key = DefaultsKey.speechToTextShortcut
        #expect(GlobalShortcut.saved(for: key, fallback: fallback, defaults: defaults) == fallback)

        defaults.set("shift:\(kVK_ANSI_R)", forKey: key)
        #expect(GlobalShortcut.saved(for: key, fallback: fallback, defaults: defaults) == fallback)

        defaults.set("command:\(kVK_ANSI_K)", forKey: key)
        #expect(GlobalShortcut.saved(for: key, fallback: fallback, defaults: defaults)
                == GlobalShortcut(keyCode: Int64(kVK_ANSI_K), modifiers: [.command]))
    }

    @Test func `displayString spaces single symbols only`() {
        #expect(GlobalShortcut.speechToTextDefault.displayString == "⇧⌘R")
        #expect(GlobalShortcut(keyCode: Int64(kVK_LeftArrow), modifiers: [.option]).displayString == "⌥ ←")
        #expect(GlobalShortcut(keyCode: Int64(kVK_ANSI_Minus), modifiers: [.command]).displayString == "⌘ -")
        #expect(GlobalShortcut(keyCode: Int64(kVK_Return), modifiers: [.command]).displayString == "⌘Return")
    }
}
