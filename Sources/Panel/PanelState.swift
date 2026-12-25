import AppKit

enum PanelPage: String, CaseIterable {
    case controls = "Kontroller"
    case routine = "Rutin"
}

final class PanelState: ObservableObject {
    @Published var micMuted = false
    @Published var keyboardOn = false
    @Published var darkMode = false
    @Published var hiddenShown = false
    @Published var serverCount = 0
    @Published var message: String?
    @Published var busy = false
    @Published var page: PanelPage = .controls

    private let services: SystemServices
    private let settings: AppSettings
    private let servers: ServerService

    init(services: SystemServices = .live, settings: AppSettings = .shared,
         servers: ServerService = SystemServers()) {
        self.services = services
        self.settings = settings
        self.servers = servers
    }

    func refresh() {
        darkMode = services.appearance.isDark
        Background.run({ [services] in
            (services.microphone.isMuted, services.backlight.isOn, services.hiddenFiles.isShown)
        }, then: { [weak self] mic, keyboard, hidden in
            self?.micMuted = mic
            self?.keyboardOn = keyboard
            self?.hiddenShown = hidden
        })
        Background.run(servers.servers) { [weak self] in
            self?.serverCount = $0.filter { !$0.isDatabase }.count
        }
    }

    func tile(for feature: Feature) -> TileModel {
        var model = TileModel(icon: feature.icon, title: feature.panelTitle, subtitle: feature.caption,
                              active: false, tint: feature.tint)
        switch feature {
        case .mic:
            model.icon = micMuted ? "mic.slash.fill" : "mic.fill"
            model.subtitle = micMuted ? "Sessiz" : "Açık"
            model.active = micMuted
        case .keyboard:
            model.icon = keyboardOn ? "light.max" : "light.min"
            model.subtitle = keyboardOn ? "Açık" : "Kapalı"
            model.active = keyboardOn
        case .appearance:
            model.icon = darkMode ? "moon.fill" : "sun.max.fill"
            model.title = darkMode ? "Koyu Mod" : "Açık Mod"
            model.subtitle = darkMode ? "Açığa geç" : "Koyuya geç"
            model.active = darkMode
        case .hidden:
            model.icon = hiddenShown ? "eye.fill" : "eye.slash.fill"
            model.subtitle = hiddenShown ? "Görünür" : "Gizli"
            model.active = hiddenShown
        case .servers:
            model.subtitle = serverCount > 0 ? "\(serverCount) açık" : "Açık yok"
            model.active = serverCount > 0
        default:
            break
        }
        return model
    }

    func perform(_ feature: Feature) {
        switch feature {
        case .mic: toggleMic()
        case .keyboard: toggleKeyboard()
        case .appearance: toggleAppearance()
        case .trash: emptyTrash()
        case .cleaner: CleanerWindowController.shared.show()
        case .memory: MemoryWindowController.shared.show()
        case .startup: StartupWindowController.shared.show()
        case .servers: ServersWindowController.shared.show()
        case .files: FilesWindowController.shared.show()
        case .uninstaller: UninstallerWindowController.shared.show()
        case .eject: ejectAll()
        case .hidden: toggleHidden()
        case .textCapture: TextCapture.start()
        case .cleaning: CleaningMode.shared.start()
        }
    }

    private func flash(_ text: String) {
        message = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            if self?.message == text { self?.message = nil }
        }
    }

    private func runBusy<T>(_ work: @escaping () -> T, then done: @escaping (T) -> Void) {
        busy = true
        Background.run(work) { [weak self] value in
            self?.busy = false
            done(value)
        }
    }

    private func toggleMic() {
        micMuted = services.microphone.toggle()
        flash(micMuted ? "Mikrofon sessize alındı" : "Mikrofon açıldı")
    }

    private func toggleKeyboard() {
        guard services.backlight.isAvailable else {
            return flash("Bu Mac'te klavye ışığı kontrolü bulunamadı")
        }
        keyboardOn = services.backlight.toggle(level: settings.keyboardLevel)
        let percent = Int((settings.keyboardLevel * 100).rounded())
        flash(keyboardOn ? "Klavye ışığı %\(percent) açıldı" : "Klavye ışığı kapatıldı")
    }

    private func toggleAppearance() {
        let dark = !darkMode
        runBusy({ [services] in services.appearance.setDark(dark) }) { [weak self] error in
            if error != nil {
                self?.flash("Sistem Ayarları › Gizlilik ve Güvenlik › Otomasyon'dan System Events izni ver")
            } else {
                self?.darkMode = dark
                self?.flash(dark ? "Koyu moda geçildi" : "Açık moda geçildi")
            }
        }
    }

    private func emptyTrash() {
        if settings.confirmTrash {
            guard Alerts.confirm("Çöp sepeti boşaltılsın mı?",
                                 "Çöp sepetindeki tüm öğeler kalıcı olarak silinecek. Bu işlem geri alınamaz.",
                                 confirm: "Boşalt") else { return }
        }
        runBusy(services.trash.empty) { [weak self] error in
            self?.flash(error.map { "Hata: \($0)" } ?? "Çöp sepeti boşaltıldı")
        }
    }

    private func ejectAll() {
        runBusy(services.disks.ejectAll) { [weak self] result in
            if !result.failed.isEmpty {
                self?.flash("Çıkarılamadı: \(result.failed.joined(separator: ", "))")
            } else if result.ejected.isEmpty {
                self?.flash("Çıkarılacak disk yok")
            } else {
                self?.flash("Çıkarıldı: \(result.ejected.joined(separator: ", "))")
            }
        }
    }

    private func toggleHidden() {
        runBusy(services.hiddenFiles.toggle) { [weak self] shown in
            self?.hiddenShown = shown
            self?.flash(shown ? "Gizli dosyalar gösteriliyor" : "Gizli dosyalar gizlendi")
        }
    }
}
