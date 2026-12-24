import AppKit
import SwiftUI

final class MemoryWindowController: AppWindowController {
    static let shared = MemoryWindowController()
    private let model = MemoryModel()

    private init() {
        super.init(Spec(title: "Bellek Temizliği", size: NSSize(width: 600, height: 560),
                        minSize: NSSize(width: 520, height: 420), resizable: true))
    }

    override func makeContent() -> AnyView { AnyView(MemoryView(model: model)) }
    override func didShow() { model.reload() }
}

final class MemoryModel: ObservableObject {
    enum Phase { case loading, ready, closing }

    @Published var phase: Phase = .ready
    @Published var usage = MemoryUsage(used: 0, total: 0)
    @Published var apps: [MemoryApp] = []
    @Published var status: String?

    private let service: MemoryService
    private let settings: AppSettings

    init(service: MemoryService = SystemMemory(), settings: AppSettings = .shared) {
        self.service = service
        self.settings = settings
    }

    var closable: [MemoryApp] { apps.filter { !isProtected($0) } }
    var protected: [MemoryApp] { apps.filter(isProtected) }
    var selected: [MemoryApp] { closable.filter(\.selected) }
    var selectedBytes: Int64 { selected.reduce(0) { $0 + $1.bytes } }
    var allSelected: Bool { !closable.isEmpty && closable.allSatisfy(\.selected) }

    func isProtected(_ app: MemoryApp) -> Bool { settings.memoryProtected.contains(app.bundleID) }

    func reload() {
        guard phase != .closing else { return }
        status = nil
        load()
    }

    func setSelected(_ id: pid_t, _ on: Bool) {
        if let i = apps.firstIndex(where: { $0.id == id }) { apps[i].selected = on }
    }

    func toggleSelectAll() {
        let target = !allSelected
        closable.forEach { setSelected($0.id, target) }
    }

    func setProtected(_ app: MemoryApp, _ on: Bool) {
        setSelected(app.id, false)
        if on { settings.memoryProtected.insert(app.bundleID) } else { settings.memoryProtected.remove(app.bundleID) }
    }

    func closeSelected() {
        let targets = selected
        guard phase == .ready, !targets.isEmpty else { return }
        guard Alerts.confirm("\(targets.count) uygulama kapatılsın mı?",
                             "\(targets.map(\.name).joined(separator: ", "))\n\nYaklaşık \(formatMemory(selectedBytes)) bellek boşalacak. Kaydedilmemiş işi olan uygulama kapanmadan önce sana sorar.",
                             confirm: "Kapat") else { return }
        phase = .closing
        status = nil
        let service = service
        Background.run({ service.close(targets.map(\.id)) }) { [weak self] result in
            self?.status = Self.summary(targets, result)
            self?.load()
        }
    }

    static func summary(_ targets: [MemoryApp], _ result: CloseResult) -> String {
        let freed = targets.filter { result.closed.contains($0.id) }.reduce(0) { $0 + $1.bytes }
        let waiting = targets.filter { result.remaining.contains($0.id) }.map(\.name)
        let closedText = "\(result.closed.count) uygulama kapandı, yaklaşık \(formatMemory(freed)) boşaldı."
        guard !waiting.isEmpty else { return closedText }
        let waitingText = "Hâlâ açık: \(waiting.joined(separator: ", ")). Sana bir şey soruyor olabilir."
        return result.closed.isEmpty ? waitingText : "\(closedText) \(waitingText)"
    }

    private func load() {
        phase = .loading
        let service = service
        let previous = Set(selected.map(\.id))
        Background.run(service.snapshot) { [weak self] snapshot in
            guard let self else { return }
            usage = snapshot.usage
            apps = snapshot.apps.map { var app = $0; app.selected = previous.contains(app.id); return app }
            phase = .ready
        }
    }
}

struct MemoryView: View {
    @ObservedObject var model: MemoryModel
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            list
            Divider()
            footer
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: Feature.memory.icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 5) {
                Text("\(formatMemory(model.usage.used)) / \(formatMemory(model.usage.total)) kullanılıyor")
                    .font(.title3.weight(.semibold)).monospacedDigit()
                ProgressView(value: model.usage.ratio).tint(pressureColor)
                HStack(spacing: 5) {
                    Circle().fill(pressureColor).frame(width: 7, height: 7)
                    Text(pressureText).font(.caption).foregroundStyle(.secondary)
                }
            }
            Button { model.reload() } label: { Image(systemName: "arrow.clockwise") }
                .help("Yenile")
                .disabled(model.phase != .ready)
        }
        .padding(16)
    }

    private var pressureColor: Color {
        switch model.usage.pressure {
        case .normal: return .green
        case .warning: return .yellow
        case .critical: return .red
        }
    }

    private var pressureText: String {
        switch model.usage.pressure {
        case .normal: return "Bellek rahat, şu an bir şey kapatmana gerek yok."
        case .warning: return "Bellek zorlanıyor, kullanmadıklarını kapatmak rahatlatır."
        case .critical: return "Bellek dolmak üzere, büyük uygulamaları kapat."
        }
    }

    private var list: some View {
        List {
            Section("Açık uygulamalar") {
                if model.closable.isEmpty {
                    Text(model.phase == .loading ? "Ölçülüyor…" : "Kapatılabilecek açık uygulama yok.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                ForEach(model.closable) { row($0, locked: false) }
            }
            if !model.protected.isEmpty {
                Section("Korunanlar") {
                    ForEach(model.protected) { row($0, locked: true) }
                }
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: false))
        .disabled(model.phase == .closing)
    }

    private func row(_ app: MemoryApp, locked: Bool) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { app.selected }, set: { model.setSelected(app.id, $0) }))
                .labelsHidden()
                .disabled(locked)
                .opacity(locked ? 0 : 1)
            if let icon = app.icon {
                Image(nsImage: icon).resizable().frame(width: 24, height: 24)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if app.inMenuBar {
                    Text("Menü çubuğunda çalışıyor").font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(formatMemory(app.bytes)).font(.system(size: 12, weight: .medium)).monospacedDigit()
                .foregroundStyle(locked ? .secondary : .primary)
            Button { model.setProtected(app, !locked) } label: {
                Image(systemName: locked ? "lock.fill" : "lock.open")
                    .font(.system(size: 12)).foregroundStyle(locked ? Color.blue : Color.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .help(locked ? "Korumayı kaldır" : "Koru: hiç kapatma")
        }
        .padding(.vertical, 3)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button(model.allSelected ? "Seçimi Kaldır" : "Hepsini Seç") { model.toggleSelectAll() }
                .disabled(model.closable.isEmpty || model.phase != .ready)
            Text(footerText).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Spacer()
            if model.phase != .ready { ProgressView().controlSize(.small) }
            Button { model.closeSelected() } label: { Text("Kapat").frame(width: 70) }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .disabled(model.selected.isEmpty || model.phase != .ready)
        }
        .padding(12)
    }

    private var footerText: String {
        if !model.selected.isEmpty {
            return "\(model.selected.count) uygulama · yaklaşık \(formatMemory(model.selectedBytes))"
        }
        return model.status ?? "Seçili uygulama yok"
    }
}
