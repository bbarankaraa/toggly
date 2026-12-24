import AppKit
import SwiftUI

final class ServersWindowController: AppWindowController {
    static let shared = ServersWindowController()
    private let model = ServersModel()

    private init() {
        super.init(Spec(title: "Açık Sunucular", size: NSSize(width: 620, height: 460),
                        minSize: NSSize(width: 520, height: 340), resizable: true))
    }

    override func makeContent() -> AnyView { AnyView(ServersView(model: model)) }
    override func didShow() { model.reload() }
}

final class ServersModel: ObservableObject {
    @Published var servers: [LocalServer] = []
    @Published var loading = false
    @Published var stopping: Set<pid_t> = []
    @Published var status: String?

    private let service: ServerService

    init(service: ServerService = SystemServers()) {
        self.service = service
    }

    var projects: [LocalServer] { servers.filter { !$0.isDatabase } }
    var databases: [LocalServer] { servers.filter(\.isDatabase) }

    func reload() {
        status = nil
        load()
    }

    func open(_ server: LocalServer) {
        if let url = server.url { NSWorkspace.shared.open(url) }
    }

    func stop(_ server: LocalServer) {
        if server.isDatabase {
            guard Alerts.confirm("\(server.kind) durdurulsun mu?",
                                 "Bu bir veritabanı. Onu kullanan projeler çalışmayı bırakır; verilerin silinmez.",
                                 confirm: "Durdur") else { return }
        }
        stop([server], force: false)
    }

    func stopAllProjects() {
        let targets = projects
        guard !targets.isEmpty,
              Alerts.confirm("\(targets.count) sunucu durdurulsun mu?",
                             targets.map { "\($0.name) (\($0.ports.map(String.init).joined(separator: ", ")))" }
                                 .joined(separator: "\n"),
                             confirm: "Hepsini Durdur") else { return }
        stop(targets, force: false)
    }

    private func stop(_ targets: [LocalServer], force: Bool) {
        let targets = targets.filter { !stopping.contains($0.id) }
        guard !targets.isEmpty else { return }
        stopping.formUnion(targets.map(\.id))
        let service = service
        Background.run({ targets.filter { !service.stop($0, force: force) } }) { [weak self] remaining in
            self?.finish(targets, remaining, forced: force)
        }
    }

    private func finish(_ targets: [LocalServer], _ remaining: [LocalServer], forced: Bool) {
        stopping.subtract(targets.map(\.id))
        let names = remaining.map(\.name).joined(separator: ", ")
        let count = targets.count - remaining.count
        status = remaining.isEmpty
            ? (count == 1 ? "\(targets[0].name) durduruldu." : "\(count) sunucu durduruldu.")
            : "Durdurulamadı: \(names)"
        load()
        if !remaining.isEmpty, !forced,
           Alerts.confirm("\(names) kapanmadı", "Zorla durdurursan yarım kalan işlemi tamamlayamaz.",
                          confirm: "Zorla Durdur") {
            stop(remaining, force: true)
        }
    }

    private func load() {
        loading = true
        Background.run(service.servers) { [weak self] servers in
            self?.servers = servers
            self?.loading = false
        }
    }
}

struct ServersView: View {
    @ObservedObject var model: ServersModel

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(icon: Feature.servers.icon, colors: [.mint, .green], title: "Açık Sunucular",
                       caption: "Terminalden ya da editörden başlatıp açık bıraktığın projeler.",
                       refreshDisabled: model.loading || !model.stopping.isEmpty, refresh: model.reload)
            Divider()
            content
            Divider()
            footer
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.servers.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                if model.loading {
                    ProgressView()
                } else {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 40)).foregroundStyle(.green)
                    Text("Açık kalan sunucu yok.").foregroundStyle(.secondary)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            List {
                if !model.projects.isEmpty {
                    Section("Projeler") { ForEach(model.projects, content: row) }
                }
                if !model.databases.isEmpty {
                    Section("Veritabanları") { ForEach(model.databases, content: row) }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: false))
        }
    }

    private func row(_ server: LocalServer) -> some View {
        HStack(spacing: 10) {
            Text(server.ports.prefix(2).map { ":\($0)" }.joined(separator: " "))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(Color.mint.opacity(0.18)))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(server.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    if server.name != server.kind {
                        Text(server.kind).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    if server.openToNetwork {
                        Image(systemName: "wifi").font(.system(size: 10)).foregroundStyle(.orange)
                            .help("Aynı ağdaki cihazlar da bağlanabilir")
                    }
                }
                Text("\(ServerRules.age(Date().timeIntervalSince(server.started))) · \(server.displayFolder)")
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if model.stopping.contains(server.id) {
                ProgressView().controlSize(.small)
            } else {
                if !server.isDatabase { Button("Aç") { model.open(server) }.controlSize(.small) }
                Button("Durdur") { model.stop(server) }.controlSize(.small).tint(.red)
            }
        }
        .padding(.vertical, 4)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(model.status ?? "Durdurmak dosyalarını silmez, terminalde Ctrl-C'ye basmak gibidir.")
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Spacer()
            Button("Hepsini Durdur") { model.stopAllProjects() }
                .disabled(model.projects.isEmpty || !model.stopping.isEmpty)
        }
        .padding(12)
    }
}
