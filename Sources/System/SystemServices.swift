import Foundation

protocol MicrophoneControl {
    var isMuted: Bool { get }
    func toggle() -> Bool
}

protocol BacklightControl {
    var isAvailable: Bool { get }
    var isOn: Bool { get }
    func toggle(level: Double) -> Bool
}

protocol TrashControl {
    func empty() -> String?
}

struct EjectResult {
    var ejected: [String] = []
    var failed: [String] = []
}

protocol DiskControl {
    func ejectAll() -> EjectResult
}

protocol HiddenFilesControl {
    var isShown: Bool { get }
    func toggle() -> Bool
}

protocol AppearanceControl {
    var isDark: Bool { get }
    func setDark(_ dark: Bool) -> String?
}

struct SystemServices {
    var microphone: MicrophoneControl
    var backlight: BacklightControl
    var trash: TrashControl
    var disks: DiskControl
    var hiddenFiles: HiddenFilesControl
    var appearance: AppearanceControl

    static let live = SystemServices(
        microphone: Microphone(),
        backlight: KeyboardBacklight.shared,
        trash: Trash(),
        disks: Disks(),
        hiddenFiles: HiddenFiles(),
        appearance: Appearance()
    )
}
