// SPDX-License-Identifier: MIT

import BabbleCore
import Carbon.HIToolbox
import Foundation

final class QuickToolHotkey {
    private static var instances: [UInt32: QuickToolHotkey] = [:]
    private static var sharedHandler: EventHandlerRef?

    private let hotKeyID: UInt32
    private var hotKeyRef: EventHotKeyRef?
    private var registeredShortcut: GlobalShortcut?
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?

    init(id: UInt32) {
        hotKeyID = id
    }

    @discardableResult
    func sync(enabled: Bool, shortcut: GlobalShortcut) -> Bool {
        guard enabled else {
            unregister()
            return true
        }
        if hotKeyRef != nil, registeredShortcut == shortcut {
            return true
        }
        unregister()
        guard Self.installSharedHandlerIfNeeded() else {
            registeredShortcut = nil
            return false
        }
        Self.instances[hotKeyID] = self
        let id = EventHotKeyID(signature: 0x4241_424C, id: hotKeyID) // 'BABL'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.carbonKeyCode,
                                         shortcut.carbonModifiers,
                                         id, GetEventDispatcherTarget(), 0, &ref)
        guard status == noErr, let ref else {
            Self.instances.removeValue(forKey: hotKeyID)
            registeredShortcut = nil
            return false
        }
        hotKeyRef = ref
        registeredShortcut = shortcut
        return true
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        hotKeyRef = nil
        registeredShortcut = nil
        Self.instances.removeValue(forKey: hotKeyID)
    }

    private static func installSharedHandlerIfNeeded() -> Bool {
        guard sharedHandler == nil else { return true }
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        let status = InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ -> OSStatus in
            var id = EventHotKeyID()
            if let event {
                GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                  EventParamType(typeEventHotKeyID), nil,
                                  MemoryLayout<EventHotKeyID>.size, nil, &id)
            }
            guard id.signature == 0x4241_424C,
                  let instance = QuickToolHotkey.instances[id.id]
            else { return OSStatus(eventNotHandledErr) }
            let kind = event.map(GetEventKind) ?? 0
            DispatchQueue.main.async {
                if kind == UInt32(kEventHotKeyPressed) {
                    instance.onPress?()
                } else if kind == UInt32(kEventHotKeyReleased) {
                    instance.onRelease?()
                }
            }
            return noErr
        }, specs.count, &specs, nil, &sharedHandler)
        if status != noErr {
            sharedHandler = nil
            return false
        }
        return true
    }
}
