import Foundation

struct HiddenFiles: HiddenFilesControl {
    var isShown: Bool {
        let value = runShell("/usr/bin/defaults", ["read", "com.apple.finder", "AppleShowAllFiles"]).1.lowercased()
        return ["1", "yes", "true"].contains(value)
    }

    func toggle() -> Bool {
        let newValue = !isShown
        runShell("/usr/bin/defaults", ["write", "com.apple.finder", "AppleShowAllFiles", "-bool", newValue ? "YES" : "NO"])
        runShell("/usr/bin/killall", ["Finder"])
        return newValue
    }
}
