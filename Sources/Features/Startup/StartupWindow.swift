import AppKit
import SwiftUI

final class StartupWindowController: AppWindowController {
    static let shared = StartupWindowController()
    private let model = StartupModel()

    private init() {
        super.init(Spec(title: "Başlangıç ve Arka Plan", size: NSSize(width: 620, height: 580),
                        minSize: NSSize(width: 540, height: 420), resizable: true))
    }

    override func makeContent() -> AnyView { AnyView(StartupView(model: model)) }
    override func didShow() { model.reload() }
}

final class StartupModel: ObservableObject {
    @Published var loginItems: [StartupItem] = []
    @Published var agents: [StartupItem] = []
    @Published var background: [MemoryApp] = []
    @Published var loginError: String?
    @Published var status: String?
    @Published var busyIDs: Set<String> = []

    private let startup: StartupService
    private let memory: MemoryService
    private let settings: AppSettings

    init(startup: StartupService = SystemStartup(), memory: MemoryService = SystemMemory(),
         settings: AppSettings = .shared) {
        self.startup = startup
        self.memory = memory
        self.settings = settings
    }

    func reload() {
        status = nil
        loadAgents()
        loadLoginItems()
        loadBackground()
    }

    func setEnabled(_ item: StartupItem, _ on: Bool) {
        guard item.canToggle, !busyIDs.contains(item.id) else { return }
        busyIDs.insert(item.id)
        let startup = startup
        Background.run({ startup.setEnabled(item, on) }) { [weak self] error in
            guard let self else { return }
            busyIDs.remove(item.id)
            status = error.map { "Değiştirilemedi: \($0)" }
                ?? "\(item.name) artık Mac açılınca \(on ? "başlayacak" : "başlamayacak")."
            if item.kind == .loginItem { loadLoginItems() } else { loadAgents() }
        }
    }

    func isProtected(_ app: MemoryApp) -> Bool { settings.memoryProtected.contains(app.bundleID) }

    func quit(_ app: MemoryApp) {
        guard !isProtected(app),
              Alerts.confirm("\(app.name) kapatılsın mı?",
                             "Arka planda çalışıyor ve yaklaşık \(formatMemory(app.bytes)) bellek kullanıyor. İstediğin zaman yeniden açabilirsin.",
                             confirm: "Kapat") else { return }
        let memory = memory
        Background.run({ memory.close([app.id]) }) { [weak self] result in
            self?.status = MemoryModel.summary([app], result)
            self?.loadBackground()
        }
    }

    func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }

    private func loadAgents() {
        Background.run(startup.agents) { [weak self] in self?.agents = $0 }
    }

    private func loadLoginItems() {
        Background.run(startup.loginItems) { [weak self] result in
            self?.loginItems = result.items
            self?.loginError = result.error
        }
    }

    private func loadBackground() {
        Background.run(memory.snapshot) { [weak self] snapshot in
            self?.background = snapshot.apps.filter(\.inMenuBar)
        }
    }
}

struct StartupView: View {
    @ObservedObject var model: StartupModel

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(icon: Feature.startup.icon, colors: [.yellow, .orange], title: "Başlangıç ve Arka Plan",
                       caption: "Kapattığın öğe silinmez, yalnızca kendiliğinden başlamaz. İstediğinde geri açarsın.",
                       refreshDisabled: !model.busyIDs.isEmpty, refresh: model.reload)
            Divider()
            list
            Divider()
            footer
        }
    }

    private var list: some View {
        List {
            Section("Mac açılınca açılan uygulamalar") {
                if model.loginError != nil {
                    note("Listeyi görmek için Sistem Ayarları › Gizlilik ve Güvenlik › Otomasyon'dan Toggly'ye System Events izni ver.")
                }
                if model.loginItems.isEmpty && model.loginError == nil { note("Açılışta başlayan uygulama yok.") }
                ForEach(model.loginItems, content: itemRow)
            }
            Section("Arka plan yardımcıları") {
                if model.agents.isEmpty { note("Uygulamaların eklediği arka plan yardımcısı yok.") }
                ForEach(model.agents, content: itemRow)
            }
            Section("Şu an arka planda çalışan uygulamalar") {
                if model.background.isEmpty { note("Arka planda çalışan uygulama yok.") }
                ForEach(model.background, content: backgroundRow)
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: false))
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
    }

    private func itemRow(_ item: StartupItem) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: iconPath(item.path))).resizable().frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    if item.running { Circle().fill(.green).frame(width: 6, height: 6).help("Şu an çalışıyor") }
                }
                Text(item.isUpdater ? "Güncelleme aracı: kapatırsan uygulama kendini güncellemeyebilir" : item.detail)
                    .font(.system(size: 10.5)).foregroundStyle(item.isUpdater ? Color.orange : Color.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if item.canToggle {
                Toggle("", isOn: Binding(get: { item.enabled }, set: { model.setEnabled(item, $0) }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    .disabled(model.busyIDs.contains(item.id))
            } else {
                Text("Yönetici öğesi").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }

    private func backgroundRow(_ app: MemoryApp) -> some View {
        HStack(spacing: 10) {
            if let icon = app.icon { Image(nsImage: icon).resizable().frame(width: 24, height: 24) }
            Text(app.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Spacer()
            Text(formatMemory(app.bytes)).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
            if model.isProtected(app) {
                Image(systemName: "lock.fill").foregroundStyle(.blue).help("Bellek penceresinde korunuyor")
            } else {
                Button("Kapat") { model.quit(app) }.controlSize(.small)
            }
        }
        .padding(.vertical, 3)
    }

    private func iconPath(_ path: String) -> String {
        guard let range = path.range(of: ".app/") else { return path }
        return String(path[..<path.index(before: range.upperBound)])
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(model.status ?? "Bazı uygulamalar yalnızca Sistem Ayarları'nda görünür.")
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Spacer()
            Button("Sistem Ayarları'nda Aç") { model.openSystemSettings() }
        }
        .padding(12)
    }
}
