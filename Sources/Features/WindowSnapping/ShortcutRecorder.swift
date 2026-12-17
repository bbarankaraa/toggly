import AppKit
import Carbon.HIToolbox
import SwiftUI

struct ShortcutRecorder: NSViewRepresentable {
    let shortcut: Shortcut?
    let onChange: (Shortcut?) -> Void

    func makeNSView(context: Context) -> ShortcutRecorderButton {
        let b = ShortcutRecorderButton()
        b.shortcut = shortcut
        b.onChange = onChange
        return b
    }

    func updateNSView(_ b: ShortcutRecorderButton, context: Context) {
        b.onChange = onChange
        if !b.isRecording { b.shortcut = shortcut }
    }
}

final class ShortcutRecorderButton: NSButton {
    var shortcut: Shortcut? { didSet { updateTitle() } }
    var onChange: ((Shortcut?) -> Void)?
    private(set) var isRecording = false { didSet { updateTitle() } }

    init() {
        super.init(frame: .zero)
        bezelStyle = .rounded
        target = self
        action = #selector(clicked)
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        updateTitle()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(width: max(120, super.intrinsicContentSize.width), height: super.intrinsicContentSize.height)
    }

    private func updateTitle() {
        title = isRecording ? "Tuşlara bas…" : (shortcut?.display ?? "Kısayol ata")
    }

    @objc private func clicked() {
        guard !isRecording else { stop(); return }
        isRecording = true
        HotKeyManager.shared.suspend()
        window?.makeFirstResponder(self)
    }

    private func stop() {
        guard isRecording else { return }
        isRecording = false
        HotKeyManager.shared.resume()
    }

    override func resignFirstResponder() -> Bool {
        stop()
        return super.resignFirstResponder()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording else { return super.performKeyEquivalent(with: event) }
        record(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else { super.keyDown(with: event); return }
        record(event)
    }

    private func record(_ event: NSEvent) {
        let code = Int(event.keyCode)
        if code == kVK_Escape { stop(); return }
        if code == kVK_Delete || code == kVK_ForwardDelete {
            shortcut = nil
            onChange?(nil)
            stop()
            return
        }
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !mods.intersection([.command, .option, .control]).isEmpty else { NSSound.beep(); return }

        let s = Shortcut(keyCode: UInt32(code), modifiers: Self.carbon(mods),
                         display: Self.symbols(mods) + Self.keyName(event))
        shortcut = s
        onChange?(s)
        stop()
    }

    private static func carbon(_ m: NSEvent.ModifierFlags) -> UInt32 {
        var r = 0
        if m.contains(.command) { r |= cmdKey }
        if m.contains(.option) { r |= optionKey }
        if m.contains(.control) { r |= controlKey }
        if m.contains(.shift) { r |= shiftKey }
        return UInt32(r)
    }

    private static func symbols(_ m: NSEvent.ModifierFlags) -> String {
        (m.contains(.control) ? "⌃" : "") + (m.contains(.option) ? "⌥" : "") +
        (m.contains(.shift) ? "⇧" : "") + (m.contains(.command) ? "⌘" : "")
    }

    private static func keyName(_ e: NSEvent) -> String {
        let special: [Int: String] = [
            kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Space: "Space", kVK_Tab: "⇥",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        if let s = special[Int(e.keyCode)] { return s }
        return (e.charactersIgnoringModifiers ?? "?").uppercased()
    }
}
