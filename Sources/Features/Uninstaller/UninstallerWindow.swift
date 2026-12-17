import AppKit
import SwiftUI

final class UninstallerWindowController: AppWindowController {
    static let shared = UninstallerWindowController()
    private let model = UninstallerModel()

    private init() {
        super.init(Spec(title: "Uygulama Kaldırıcı", size: NSSize(width: 820, height: 560),
                        minSize: NSSize(width: 720, height: 460), resizable: true))
    }

    override func makeContent() -> AnyView { AnyView(UninstallerView(model: model)) }
    override func willShow() { model.loadApps() }
}

final class UninstallerModel: ObservableObject {
    enum Phase { case idle, scanning, ready, removingApp, leftovers, deleting }

    @Published var apps: [InstalledApp] = []
    @Published var search = ""
    @Published var selectedID: String? { didSet { if selectedID != oldValue { scanSelected() } } }
    @Published var phase: Phase = .idle
    @Published var found: [Leftover] = []
    @Published var leftovers: [Leftover] = []
    @Published var removedAppName = ""
    @Published var status: String?

    var filtered: [InstalledApp] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? apps : apps.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }
    var selectedApp: InstalledApp? { apps.first { $0.id == selectedID } }
    var selectedLeftovers: [Leftover] { leftovers.filter { $0.selected } }
    var allSelected: Bool { !leftovers.isEmpty && leftovers.allSatisfy { $0.selected } }

    func loadApps() {
        Background.run(AppScanner.removableApps) { [weak self] list in self?.apps = list }
    }

    private func scanSelected() {
        status = nil
        leftovers = []
        guard let app = selectedApp else { phase = .idle; found = []; return }
        phase = .scanning
        Background.run({
            AppScanner.scan(app).map { item -> Leftover in
                var sized = item
                sized.size = AppScanner.size(of: item.url)
                return sized
            }
        }) { [weak self] items in
            guard let self, selectedID == app.id else { return }
            found = items
            phase = .ready
        }
    }

    func removeApp() {
        guard let app = selectedApp, let appItem = found.first(where: { $0.kind == .app }) else { return }

        if let running = runningInstances(of: app), !running.isEmpty {
            guard Alerts.confirm("\(app.name) şu an açık",
                                 "Kaldırmadan önce kapatılması gerekiyor. Kaydedilmemiş işlerin varsa önce kaydet.",
                                 confirm: "Kapat ve Devam Et", style: .informational) else { return }
            running.forEach { $0.terminate() }
            let deadline = Date().addingTimeInterval(8)
            while Date() < deadline, running.contains(where: { !$0.isTerminated }) {
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            if running.contains(where: { !$0.isTerminated }) {
                status = "\(app.name) kapanmadı. Elle kapatıp tekrar dene."
                return
            }
        }

        guard Alerts.confirm("\(app.name) kaldırılsın mı?",
                             "Uygulama Çöp Sepeti'ne taşınacak. Ardından kalan dosyalarını gösterip hangilerinin silineceğini soracağım.",
                             confirm: "Kaldır") else { return }

        phase = .removingApp
        let rest = found.filter { $0.kind != .app }
        Background.run({ AppRemover.remove([appItem]) }) { [weak self] r in
            guard let self else { return }
            guard !r.trashed.isEmpty else {
                phase = .ready
                status = "Uygulama kaldırılamadı. Toggly'ye Sistem Ayarları › Gizlilik ve Güvenlik › Uygulama Yönetimi izni vermen gerekebilir."
                return
            }
            removedAppName = app.name
            leftovers = rest.map { var item = $0; item.selected = false; return item }
            apps.removeAll { $0.id == app.id }
            phase = .leftovers
            if leftovers.isEmpty { status = "\(app.name) kaldırıldı. Kalıntı dosya bulunamadı." }
        }
    }

    private func runningInstances(of app: InstalledApp) -> [NSRunningApplication]? {
        NSWorkspace.shared.runningApplications.filter {
            $0.bundleURL?.standardizedFileURL == app.url.standardizedFileURL ||
            (app.bundleID != nil && $0.bundleIdentifier == app.bundleID)
        }
    }

    func setSelected(_ id: String, _ on: Bool) {
        if let i = leftovers.firstIndex(where: { $0.id == id }) { leftovers[i].selected = on }
    }

    func toggleSelectAll() {
        let target = !allSelected
        for i in leftovers.indices { leftovers[i].selected = target }
    }

    func deleteSelected() {
        let items = selectedLeftovers
        guard !items.isEmpty else { return }
        guard Alerts.confirm("\(items.count) öğe silinsin mi?",
                             "Seçilen dosyalar (\(formatSize(totalSize(items)))) Çöp Sepeti'ne taşınacak. Çöpü boşaltana kadar geri alabilirsin.",
                             confirm: "Sil") else { return }

        phase = .deleting
        Background.run({ AppRemover.remove(items) }) { [weak self] r in
            guard let self else { return }
            let gone = Set(r.trashed.map(\.id))
            leftovers.removeAll { gone.contains($0.id) }
            phase = .leftovers
            status = r.failed.isEmpty
                ? "\(r.trashed.count) öğe Çöp Sepeti'ne taşındı."
                : "\(r.trashed.count) öğe taşındı, \(r.failed.count) öğe taşınamadı (izin gerekebilir)."
        }
    }

    func finish() {
        leftovers = []
        status = nil
        selectedID = nil
        phase = .idle
    }

    func totalSize(_ items: [Leftover]) -> Int64 { items.compactMap { $0.size }.reduce(0, +) }
}

struct UninstallerView: View {
    @ObservedObject var model: UninstallerModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 250)
            Divider()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var sidebar: some View {
        VStack(spacing: 8) {
            TextField("Uygulama ara", text: $model.search)
                .textFieldStyle(.roundedBorder)
                .padding([.horizontal, .top], 10)
            List(selection: $model.selectedID) {
                ForEach(model.filtered) { app in
                    HStack(spacing: 8) {
                        Image(nsImage: app.icon).resizable().frame(width: 22, height: 22)
                        Text(app.name).lineLimit(1)
                    }
                    .tag(app.id)
                }
            }
            .listStyle(.sidebar)
            .disabled(model.phase == .removingApp || model.phase == .deleting)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch model.phase {
        case .leftovers, .deleting:
            leftoversView
        case .scanning, .removingApp:
            VStack(spacing: 12) {
                ProgressView()
                Text(model.phase == .scanning ? "Dosyalar taranıyor…" : "Uygulama kaldırılıyor…")
                    .foregroundStyle(.secondary)
            }
        case .ready:
            if let app = model.selectedApp { appView(app) } else { placeholder }
        case .idle:
            placeholder
        }
    }

    private var placeholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "xmark.app").font(.system(size: 44, weight: .light)).foregroundStyle(.secondary)
            Text("Kaldırmak istediğin uygulamayı soldan seç").foregroundStyle(.secondary)
        }
    }

    private func appView(_ app: InstalledApp) -> some View {
        let rest = model.found.filter { $0.kind != .app }
        let appSize = model.found.first { $0.kind == .app }?.size ?? 0
        return VStack(spacing: 16) {
            Spacer()
            Image(nsImage: app.icon).resizable().frame(width: 96, height: 96)
            VStack(spacing: 4) {
                Text(app.name).font(.title2.weight(.semibold))
                Text([app.version.map { "Sürüm \($0)" }, app.bundleID].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                Text("Uygulama: \(formatSize(appSize)) · Bulunan kalıntı: \(rest.count) öğe (\(formatSize(model.totalSize(rest))))")
                    .font(.callout).foregroundStyle(.secondary).padding(.top, 4)
            }
            Button(role: .destructive) { model.removeApp() } label: {
                Text("Kaldır").frame(width: 140)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .tint(.red)
            Text("Uygulama Çöp Sepeti'ne taşınır. Sonra kalan dosyaları tek tek seçebilirsin.")
                .font(.caption).foregroundStyle(.secondary)
            if let s = model.status { Text(s).font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center) }
            Spacer()
        }
        .padding(24)
    }

    private var leftoversView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("\(model.removedAppName) kaldırıldı").font(.headline)
            }
            if model.leftovers.isEmpty {
                Text(model.status ?? "Silinecek başka dosya kalmadı.").foregroundStyle(.secondary)
                Spacer()
            } else {
                Text("Bu dosyaları da silelim mi? Silmek istediklerini seç.")
                    .foregroundStyle(.secondary)
                List {
                    ForEach(model.leftovers) { item in
                        HStack {
                            Toggle(isOn: Binding(get: { item.selected },
                                                 set: { model.setSelected(item.id, $0) })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.kind.title).font(.system(size: 12, weight: .semibold))
                                    Text(item.displayPath)
                                        .font(.system(size: 11)).foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.middle)
                                }
                            }
                            Spacer()
                            Text(item.size.map(formatSize) ?? "—")
                                .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .contextMenu {
                            if item.receiptID == nil {
                                Button("Finder'da Göster") {
                                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                if let s = model.status { Text(s).font(.caption).foregroundStyle(.secondary) }
            }
            HStack {
                if !model.leftovers.isEmpty {
                    Button(model.allSelected ? "Seçimi Kaldır" : "Hepsini Seç") { model.toggleSelectAll() }
                    let sel = model.selectedLeftovers
                    Text(sel.isEmpty ? "Seçili öğe yok" : "\(sel.count) öğe · \(formatSize(model.totalSize(sel)))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.phase == .deleting { ProgressView().controlSize(.small) }
                Button("Bitti") { model.finish() }
                if !model.leftovers.isEmpty {
                    Button(role: .destructive) { model.deleteSelected() } label: { Text("Sil").frame(width: 60) }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .disabled(model.selectedLeftovers.isEmpty || model.phase == .deleting)
                }
            }
        }
        .padding(16)
    }
}
