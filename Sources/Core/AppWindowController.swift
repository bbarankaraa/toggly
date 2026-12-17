import AppKit
import SwiftUI

class AppWindowController: NSObject, NSWindowDelegate {
    struct Spec {
        var title: String
        var size: NSSize
        var minSize: NSSize?
        var resizable = false
        var closesMenuPanel = true
    }

    private(set) var window: NSWindow?
    private let spec: Spec

    init(_ spec: Spec) {
        self.spec = spec
    }

    func makeContent() -> AnyView { AnyView(EmptyView()) }
    func willShow() {}
    func didShow() {}

    func show() {
        if spec.closesMenuPanel { StatusBarController.shared.closePopover() }
        willShow()
        if window == nil { window = makeWindow() }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        didShow()
    }

    func close() { window?.close() }

    private func makeWindow() -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        if spec.resizable { style.insert(.resizable) }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: spec.size), styleMask: style,
                              backing: .buffered, defer: false)
        window.title = spec.title
        window.isReleasedWhenClosed = false
        if let min = spec.minSize { window.minSize = min }
        window.contentView = NSHostingView(rootView: makeContent())
        window.center()
        window.delegate = self
        return window
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        DispatchQueue.main.async {
            let stillOpen = NSApp.windows.contains {
                $0 !== closing && $0.isVisible && $0.styleMask.contains(.titled)
            }
            if !stillOpen { NSApp.setActivationPolicy(.accessory) }
        }
    }
}
