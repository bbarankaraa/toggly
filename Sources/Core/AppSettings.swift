import Foundation
import ServiceManagement

enum OCRLanguage: String, CaseIterable, Identifiable {
    case auto, turkish, english
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Otomatik (Türkçe + İngilizce)"
        case .turkish: return "Türkçe"
        case .english: return "İngilizce"
        }
    }
    var codes: [String] {
        switch self {
        case .auto: return ["tr-TR", "en-US"]
        case .turkish: return ["tr-TR"]
        case .english: return ["en-US"]
        }
    }
}

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    @Published var keyboardLevel: Double { didSet { d.set(keyboardLevel, forKey: "keyboardLevel") } }
    @Published var escCount: Int { didSet { d.set(escCount, forKey: "escCount") } }
    @Published var confirmTrash: Bool { didSet { d.set(confirmTrash, forKey: "confirmTrash") } }
    @Published var compactPanel: Bool { didSet { d.set(compactPanel, forKey: "compactPanel") } }
    @Published var ocrLanguage: OCRLanguage { didSet { d.set(ocrLanguage.rawValue, forKey: "ocrLanguage") } }
    @Published var ocrJoinLines: Bool { didSet { d.set(ocrJoinLines, forKey: "ocrJoinLines") } }
    @Published var featureOrder: [Feature] {
        didSet { d.set(featureOrder.map(\.rawValue), forKey: "featureOrder") }
    }
    @Published var hiddenFeatures: Set<String> { didSet { d.set(Array(hiddenFeatures), forKey: "hiddenFeatures") } }

    @Published var memoryProtected: Set<String> {
        didSet { d.set(Array(memoryProtected), forKey: "memoryProtected") }
    }

    @Published var snapMaximizeEnabled: Bool {
        didSet { d.set(snapMaximizeEnabled, forKey: "snapMaximizeEnabled"); HotKeyManager.shared.reload() }
    }
    @Published var snapAlmostEnabled: Bool {
        didSet { d.set(snapAlmostEnabled, forKey: "snapAlmostEnabled"); HotKeyManager.shared.reload() }
    }
    @Published var snapMaximizeShortcut: Shortcut? {
        didSet { saveShortcut(snapMaximizeShortcut, "snapMaximizeShortcut"); HotKeyManager.shared.reload() }
    }
    @Published var snapAlmostShortcut: Shortcut? {
        didSet { saveShortcut(snapAlmostShortcut, "snapAlmostShortcut"); HotKeyManager.shared.reload() }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != oldValue else { return }
            do {
                if launchAtLogin { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Toggly girişte başlatma hatası: \(error)")
                DispatchQueue.main.async { self.launchAtLogin = SMAppService.mainApp.status == .enabled }
            }
        }
    }

    private init() {
        d.register(defaults: ["keyboardLevel": 0.5, "escCount": 5, "confirmTrash": true,
                              "ocrLanguage": OCRLanguage.auto.rawValue, "ocrJoinLines": false,
                              "snapMaximizeEnabled": true, "snapAlmostEnabled": true,
                              "memoryProtected": ["com.google.Chrome"]])
        keyboardLevel = d.double(forKey: "keyboardLevel")
        escCount = d.integer(forKey: "escCount")
        confirmTrash = d.bool(forKey: "confirmTrash")
        compactPanel = d.bool(forKey: "compactPanel")
        ocrLanguage = OCRLanguage(rawValue: d.string(forKey: "ocrLanguage") ?? "") ?? .auto
        ocrJoinLines = d.bool(forKey: "ocrJoinLines")
        hiddenFeatures = Set(d.stringArray(forKey: "hiddenFeatures") ?? [])
        memoryProtected = Set(d.stringArray(forKey: "memoryProtected") ?? [])
        var order = (d.stringArray(forKey: "featureOrder") ?? []).compactMap(Feature.init(rawValue:))
        order += Feature.allCases.filter { !order.contains($0) }
        featureOrder = order
        snapMaximizeEnabled = d.bool(forKey: "snapMaximizeEnabled")
        snapAlmostEnabled = d.bool(forKey: "snapAlmostEnabled")
        snapMaximizeShortcut = Self.loadShortcut(d, "snapMaximizeShortcut", default: .defaultMaximize)
        snapAlmostShortcut = Self.loadShortcut(d, "snapAlmostShortcut", default: .defaultAlmost)
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private static func loadShortcut(_ d: UserDefaults, _ key: String, default def: Shortcut) -> Shortcut? {
        guard let data = d.data(forKey: key) else { return def }
        if data.isEmpty { return nil }
        return (try? JSONDecoder().decode(Shortcut.self, from: data)) ?? def
    }

    private func saveShortcut(_ s: Shortcut?, _ key: String) {
        d.set(s.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: key)
    }

    var visibleFeatures: [Feature] { featureOrder.filter { !hiddenFeatures.contains($0.rawValue) } }

    func isVisible(_ f: Feature) -> Bool { !hiddenFeatures.contains(f.rawValue) }

    func setVisible(_ f: Feature, _ on: Bool) {
        if on { hiddenFeatures.remove(f.rawValue) } else { hiddenFeatures.insert(f.rawValue) }
    }
}
