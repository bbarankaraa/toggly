import AppKit

final class KeyboardBacklight: BacklightControl {
    static let shared = KeyboardBacklight()
    private var client: NSObject?

    private typealias GetFn = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias SetFn = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
    private typealias AutoFn = @convention(c) (AnyObject, Selector, Bool, UInt64) -> Bool

    private init() {
        _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
        if let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type {
            client = cls.init()
        }
    }

    var isAvailable: Bool { client != nil }
    var isOn: Bool { brightness > 0.01 }

    func toggle(level: Double) -> Bool {
        let turnOn = !isOn
        setBrightness(turnOn ? Float(level) : 0)
        return turnOn
    }

    private var keyboardID: UInt64 {
        let sel = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard let c = client, c.responds(to: sel),
              let ids = c.perform(sel)?.takeUnretainedValue() as? [NSNumber],
              let first = ids.first else { return 1 }
        return first.uint64Value
    }

    private func call<T>(_ name: String, as type: T.Type) -> (NSObject, Selector, T)? {
        guard let c = client else { return nil }
        let sel = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(object_getClass(c), sel) else { return nil }
        return (c, sel, unsafeBitCast(method_getImplementation(method), to: type))
    }

    private var brightness: Float {
        guard let (c, sel, get) = call("brightnessForKeyboard:", as: GetFn.self) else { return 0 }
        return get(c, sel, keyboardID)
    }

    @discardableResult
    private func setBrightness(_ value: Float) -> Bool {
        let id = keyboardID
        if let (c, sel, auto) = call("enableAutoBrightness:forKeyboard:", as: AutoFn.self) {
            _ = auto(c, sel, false, id)
        }
        guard let (c, sel, set) = call("setBrightness:forKeyboard:", as: SetFn.self) else { return false }
        return set(c, sel, value, id)
    }
}
