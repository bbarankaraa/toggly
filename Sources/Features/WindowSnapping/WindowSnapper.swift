import AppKit
import ApplicationServices
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var display: String

    static let defaultMaximize = Shortcut(keyCode: UInt32(kVK_Return),
                                          modifiers: UInt32(controlKey | optionKey), display: "⌃⌥↩")
    static let defaultAlmost = Shortcut(keyCode: UInt32(kVK_Return),
                                        modifiers: UInt32(controlKey | optionKey | shiftKey), display: "⌃⌥⇧↩")
}

enum WindowSnapper {
    enum Mode { case maximize, almostMaximize }

    static let almostRatio: CGFloat = 0.90

    static func apply(_ mode: Mode) {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(opts) else { return }

        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)

        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return }
        let window = value as! AXUIElement

        let current = frame(of: window) ?? .zero
        let screen = screen(forAXFrame: current)
        var target = screen.visibleFrame

        if mode == .almostMaximize {
            let w = target.width * almostRatio, h = target.height * almostRatio
            target = CGRect(x: target.midX - w / 2, y: target.midY - h / 2, width: w, height: h)
        }

        let axTarget = toAX(target)
        setSize(window, axTarget.size)
        setPosition(window, axTarget.origin)
        setSize(window, axTarget.size)
    }

    private static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    private static func toAX(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    private static func screen(forAXFrame ax: CGRect) -> NSScreen {
        let cocoa = CGRect(x: ax.minX, y: primaryHeight - ax.maxY, width: ax.width, height: ax.height)
        let best = NSScreen.screens.max { a, b in
            area(a.frame.intersection(cocoa)) < area(b.frame.intersection(cocoa))
        }
        if let best, area(best.frame.intersection(cocoa)) > 0 { return best }
        return NSScreen.main ?? NSScreen.screens[0]
    }

    private static func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }

    private static func frame(of window: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?, sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        AXValueGetValue(posRef as! AXValue, .cgPoint, &p)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &s)
        return CGRect(origin: p, size: s)
    }

    private static func setPosition(_ window: AXUIElement, _ p: CGPoint) {
        var p = p
        if let v = AXValueCreate(.cgPoint, &p) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, v)
        }
    }

    private static func setSize(_ window: AXUIElement, _ s: CGSize) {
        var s = s
        if let v = AXValueCreate(.cgSize, &s) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, v)
        }
    }
}

final class HotKeyManager {
    static let shared = HotKeyManager()

    private var refs: [EventHotKeyRef] = []
    private var handlerInstalled = false
    private var suspended = false
    private static let signature: OSType = 0x54474C59

    func reload() {
        unregisterAll()
        guard !suspended else { return }
        installHandlerIfNeeded()
        let s = AppSettings.shared
        if s.snapMaximizeEnabled, let k = s.snapMaximizeShortcut { register(k, id: 1) }
        if s.snapAlmostEnabled, let k = s.snapAlmostShortcut { register(k, id: 2) }
    }

    func suspend() { suspended = true; unregisterAll() }
    func resume() { suspended = false; reload() }

    fileprivate func fire(_ id: UInt32) {
        switch id {
        case 1: WindowSnapper.apply(.maximize)
        case 2: WindowSnapper.apply(.almostMaximize)
        default: break
        }
    }

    private func register(_ k: Shortcut, id: UInt32) {
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: Self.signature, id: id)
        if RegisterEventHotKey(k.keyCode, k.modifiers, hkID, GetApplicationEventTarget(), 0, &ref) == noErr,
           let ref {
            refs.append(ref)
        } else {
            NSLog("Toggly: kısayol kaydedilemedi (\(k.display)), başka bir uygulama kullanıyor olabilir")
        }
    }

    private func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            if hk.signature == HotKeyManager.signature {
                DispatchQueue.main.async { HotKeyManager.shared.fire(hk.id) }
            }
            return noErr
        }, 1, &spec, nil, nil)
        handlerInstalled = true
    }
}
