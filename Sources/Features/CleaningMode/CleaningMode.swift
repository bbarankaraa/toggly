import AppKit
import ApplicationServices
import SwiftUI

final class CleaningMode: ObservableObject {
    static let shared = CleaningMode()

    @Published private(set) var isActive = false
    @Published private(set) var escCount = 0

    var requiredEsc: Int { AppSettings.shared.escCount }
    private static let escWindow: TimeInterval = 3

    private var windows: [NSWindow] = []
    fileprivate var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var lastEsc = Date.distantPast

    func start() {
        guard !isActive else { return }

        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(opts) else {
            if Alerts.confirm("Erişilebilirlik izni gerekli",
                              "Temizlik modunda klavyeyi kilitleyebilmek için Sistem Ayarları › Gizlilik ve Güvenlik › Erişilebilirlik bölümünden Toggly'ye izin ver, sonra tekrar dene.",
                              confirm: "Ayarları Aç", style: .informational) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }
            return
        }

        guard installTap() else {
            Alerts.inform("Klavye kilitlenemedi",
                          "Olay yakalayıcı oluşturulamadı. İzinleri kontrol edip uygulamayı yeniden başlat.",
                          style: .warning)
            return
        }

        escCount = 0
        isActive = true

        StatusBarController.shared.closePopover()

        for screen in NSScreen.screens {
            let w = CleaningWindow(contentRect: screen.frame, styleMask: [.borderless],
                                   backing: .buffered, defer: false)
            w.setFrame(screen.frame, display: true)
            w.level = .screenSaver
            w.backgroundColor = .black
            w.isOpaque = true
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: CleaningView(mode: self))
            w.makeKeyAndOrderFront(nil)
            windows.append(w)
        }

        NSApp.activate(ignoringOtherApps: true)
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching,
                                     .disableForceQuit, .disableSessionTermination,
                                     .disableHideApplication, .disableAppleMenu]
    }

    func stop() {
        guard isActive else { return }
        removeTap()
        NSApp.presentationOptions = []
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        isActive = false
        escCount = 0
    }

    fileprivate func escPressed() {
        let now = Date()
        if now.timeIntervalSince(lastEsc) > Self.escWindow { escCount = 0 }
        lastEsc = now
        escCount += 1
        if escCount >= requiredEsc { stop() }
    }

    private func installTap() -> Bool {
        let types: [UInt64] = [UInt64(CGEventType.keyDown.rawValue),
                               UInt64(CGEventType.keyUp.rawValue),
                               UInt64(CGEventType.flagsChanged.rawValue),
                               14]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1) }

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let mode = Unmanaged<CleaningMode>.fromOpaque(refcon).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let t = mode.tap { CGEvent.tapEnable(tap: t, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            if type == .keyDown {
                let code = event.getIntegerValueField(.keyboardEventKeycode)
                let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                if code == 53 && !isRepeat { mode.escPressed() }
            }
            return nil
        }

        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask,
                                          callback: callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            return false
        }
        self.tap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func removeTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        runLoopSource = nil
    }
}

final class CleaningWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

struct CleaningView: View {
    @ObservedObject var mode: CleaningMode

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 28) {
                Image(systemName: "sparkles")
                    .font(.system(size: 56, weight: .light))
                    .foregroundStyle(.white.opacity(0.85))
                Text("Temizlik Modu")
                    .font(.system(size: 52, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text("Klavye kilitli. Gönül rahatlığıyla silebilirsin.")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.6))

                Button(action: { mode.stop() }) {
                    Text("Kapat")
                        .font(.title2.weight(.semibold))
                        .padding(.horizontal, 44)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(.white))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                .padding(.top, 12)

                HStack(spacing: 8) {
                    ForEach(0..<mode.requiredEsc, id: \.self) { i in
                        Circle()
                            .fill(i < mode.escCount ? Color.white : Color.white.opacity(0.2))
                            .frame(width: 10, height: 10)
                    }
                }
                Text("Çıkmak için ESC'ye art arda \(mode.requiredEsc) kez bas")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }
}
