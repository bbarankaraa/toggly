import Foundation

struct Appearance: AppearanceControl {
    var isDark: Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    func setDark(_ dark: Bool) -> String? {
        runAppleScript("tell application \"System Events\" to tell appearance preferences to set dark mode to \(dark)").1
    }
}
