import Foundation

struct Microphone: MicrophoneControl {
    private let savedKey = "savedInputVolume"
    private let fallbackVolume = 75

    private var inputVolume: Int {
        Int(runAppleScript("input volume of (get volume settings)").0?.int32Value ?? 0)
    }

    var isMuted: Bool { inputVolume == 0 }

    func toggle() -> Bool {
        let current = inputVolume
        if current > 0 {
            UserDefaults.standard.set(current, forKey: savedKey)
            runAppleScript("set volume input volume 0")
            return true
        }
        let saved = UserDefaults.standard.integer(forKey: savedKey)
        runAppleScript("set volume input volume \(saved > 0 ? saved : fallbackVolume)")
        return false
    }
}
