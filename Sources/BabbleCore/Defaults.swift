// SPDX-License-Identifier: MIT

import Foundation

package enum DefaultsKey {
    package static let speechToTextShortcutEnabled = "speechToTextShortcutEnabled"
    package static let speechToTextShortcut = "speechToTextShortcut"
    package static let menuBarIconHidden = "menuBarIconHidden"
    package static let formattingMode = "formattingMode"
}

package enum Defaults {
    package static func register(in defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            DefaultsKey.speechToTextShortcutEnabled: true,
            DefaultsKey.speechToTextShortcut: GlobalShortcut.speechToTextDefault.storageValue,
            DefaultsKey.menuBarIconHidden: false,
        ])
    }
}
