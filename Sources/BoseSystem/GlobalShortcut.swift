import AppKit
import Carbon.HIToolbox

/// A key plus modifiers that works from any app (see `GlobalHotKey`).
public struct GlobalShortcut: Equatable, Sendable {
    /// Virtual key code (kVK_*), independent of keyboard layout.
    public let keyCode: UInt32
    public let modifiers: NSEvent.ModifierFlags

    static let chordModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    /// ⌃⌥N: cycle noise modes. Unused by macOS and common window managers.
    public static let cycleModesDefault = GlobalShortcut(keyCode: UInt32(kVK_ANSI_N), modifiers: [.control, .option])

    public init(keyCode: UInt32, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection(Self.chordModifiers)
    }

    /// A global shortcut needs ⌘, ⌃ or ⌥, or it would swallow ordinary typing.
    public var isUsable: Bool { !modifiers.intersection([.command, .control, .option]).isEmpty }

    /// "⌃⌥N", in the order macOS menus use.
    public var symbols: String { symbols(keyName: Self.keyName(for: keyCode)) }

    func symbols(keyName: String) -> String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + keyName
    }

    // MARK: Storage: "keyCode:modifiers"

    public var stored: String { "\(keyCode):\(modifiers.rawValue)" }

    public init?(stored: String) {
        let parts = stored.split(separator: ":")
        guard parts.count == 2, let key = UInt32(parts[0]), let flags = UInt(parts[1]) else { return nil }
        self.init(keyCode: key, modifiers: NSEvent.ModifierFlags(rawValue: flags))
    }

    // MARK: Key names

    static let specialKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18",
        kVK_F19: "F19", kVK_F20: "F20",
    ]

    /// What the key prints on the current keyboard layout ("N" on QWERTY).
    public static func keyName(for keyCode: UInt32) -> String {
        if let special = specialKeys[Int(keyCode)] { return special }
        return typedCharacter(for: keyCode)?.uppercased() ?? "Key \(keyCode)"
    }

    private static func typedCharacter(for keyCode: UInt32) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeys: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0,
                                        UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit),
                                        &deadKeys, characters.count, &length, &characters)
            guard status == noErr, length > 0 else { return nil }
            let text = String(utf16CodeUnits: characters, count: length).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
    }
}

/// A system-wide hot key through Carbon's `RegisterEventHotKey`: works from
/// any app, needs no Accessibility permission, and fails if another app has
/// already registered the same combination.
@MainActor
public final class GlobalHotKey {
    private var reference: EventHotKeyRef?
    private var handlerInstalled = false
    private static var actions: [UInt32: @MainActor () -> Void] = [:]
    private static var nextID: UInt32 = 1
    private let id: UInt32

    public init() {
        id = Self.nextID
        Self.nextID += 1
    }

    /// Registers `shortcut` (replacing any earlier one). Returns false when
    /// macOS refuses it, usually because another app uses it.
    @discardableResult
    public func register(_ shortcut: GlobalShortcut, action: @escaping @MainActor () -> Void) -> Bool {
        unregister()
        Self.installHandler()
        var modifiers: UInt32 = 0
        if shortcut.modifiers.contains(.command) { modifiers |= UInt32(cmdKey) }
        if shortcut.modifiers.contains(.option) { modifiers |= UInt32(optionKey) }
        if shortcut.modifiers.contains(.control) { modifiers |= UInt32(controlKey) }
        if shortcut.modifiers.contains(.shift) { modifiers |= UInt32(shiftKey) }
        let hotKeyID = EventHotKeyID(signature: OSType(0x626F_7365), id: id)   // 'bose'
        let status = RegisterEventHotKey(shortcut.keyCode, modifiers, hotKeyID, GetEventDispatcherTarget(),
                                         OptionBits(kEventHotKeyExclusive), &reference)
        guard status == noErr else {
            reference = nil
            return false
        }
        Self.actions[id] = action
        return true
    }

    public func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        Self.actions[id] = nil
    }

    private static var installed = false

    private static func installHandler() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let id = hotKeyID.id
            MainActor.assumeIsolated { GlobalHotKey.actions[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
