import AppKit
import SwiftUI

@main
struct TogglyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Ayarlar…") { SettingsWindowController.shared.show() }
                        .keyboardShortcut(",")
                }
            }
    }
}

let menuBarIcon: NSImage = {
    let img = Bundle.main.image(forResource: "MenuBarIcon")
        ?? NSImage(systemSymbolName: "switch.2", accessibilityDescription: "Toggly")!
    img.isTemplate = true
    return img
}()

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        StatusBarController.shared.setup()
        HotKeyManager.shared.reload()
    }
}
