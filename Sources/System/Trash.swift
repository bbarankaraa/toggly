import Foundation

struct Trash: TrashControl {
    func empty() -> String? {
        runAppleScript("""
        tell application "Finder"
            if (count of items of trash) > 0 then empty trash
        end tell
        """).1
    }
}
