import AppKit
import SwiftUI

final class FilesWindowController: AppWindowController {
    static let shared = FilesWindowController()
    private let model = FilesModel()

    private init() {
        super.init(Spec(title: "Büyük ve Kopya Dosyalar", size: NSSize(width: 720, height: 600),
                        minSize: NSSize(width: 600, height: 440), resizable: true))
    }

    override func makeContent() -> AnyView { AnyView(FilesView(model: model)) }
    override func didShow() { if model.phase == .idle { model.scan() } }
}

final class FilesModel: ObservableObject {
    enum Phase { case idle, scanning, ready, trashing }
    enum Page: String, CaseIterable {
        case large = "Büyük"
        case installers = "Kurulum"
        case duplicates = "Kopyalar"
    }

    @Published var phase: Phase = .idle
    @Published var page: Page = .large { didSet { selected = [] } }
    @Published var large: [FileItem] = []
    @Published var installers: [FileItem] = []
    @Published var groups: [DuplicateGroup] = []
    @Published var selected: Set<String> = []
    @Published var status: String?

    private let service: FileService

    init(service: FileService = FileScanner()) {
        self.service = service
    }

    var visibleFiles: [FileItem] {
        switch page {
        case .large: return large
        case .installers: return installers
        case .duplicates: return groups.flatMap(\.files)
        }
    }
    var selectedFiles: [FileItem] { visibleFiles.filter { selected.contains($0.id) } }
    var selectedBytes: Int64 { selectedFiles.reduce(0) { $0 + $1.size } }

    func scan() {
        guard phase != .scanning, phase != .trashing else { return }
        phase = .scanning
        status = nil
        selected = []
        let service = service
        Background.run({ () -> ([FileItem], [DuplicateGroup]) in
            let files = service.scan()
            return (files, service.duplicates(in: files))
        }) { [weak self] files, groups in
            guard let self else { return }
            let sorted = files.sorted { $0.size > $1.size }
            installers = sorted.filter(\.isInstaller)
            large = sorted.filter { !$0.isInstaller && $0.size >= FileScanner.largeLimit }
            self.groups = groups
            phase = .ready
        }
    }

    func setSelected(_ file: FileItem, _ on: Bool) {
        guard on else { selected.remove(file.id); return }
        if page == .duplicates, let group = groups.first(where: { $0.files.contains(file) }),
           group.files.allSatisfy({ $0.id == file.id || selected.contains($0.id) }) {
            status = "Her dosyanın en az bir kopyası kalmalı."
            return
        }
        selected.insert(file.id)
    }

    func selectExtraCopies() {
        selected = Set(groups.flatMap { $0.files.dropFirst() }.map(\.id))
    }

    func trashSelected() {
        let files = selectedFiles
        guard phase == .ready, !files.isEmpty else { return }
        let cloud = files.contains(where: \.inCloud)
            ? "\n\nSeçilenlerin bir kısmı iCloud'da: silersen diğer cihazlarından da silinir." : ""
        guard Alerts.confirm("\(files.count) dosya Çöp Sepeti'ne taşınsın mı?",
                             "Toplam \(formatSize(selectedBytes)). Çöpü boşaltana kadar geri alabilirsin.\(cloud)",
                             confirm: "Çöpe Taşı") else { return }
        phase = .trashing
        let service = service
        let safe = page == .duplicates ? Self.keepingOneCopy(files, groups, service.isUnchanged) : files
        Background.run({ service.trash(safe) }) { [weak self] result in
            self?.finish(result, skipped: files.count - safe.count)
        }
    }

    static func keepingOneCopy(_ files: [FileItem], _ groups: [DuplicateGroup],
                               _ isUnchanged: (FileItem) -> Bool) -> [FileItem] {
        let chosen = Set(files.map(\.id))
        return groups.flatMap { group -> [FileItem] in
            let keepers = group.files.filter { !chosen.contains($0.id) }
            return keepers.contains(where: isUnchanged) ? group.files.filter { chosen.contains($0.id) } : []
        }
    }

    private func finish(_ result: TrashResult, skipped: Int) {
        large.removeAll { result.trashed.contains($0.id) }
        installers.removeAll { result.trashed.contains($0.id) }
        for i in groups.indices { groups[i].files.removeAll { result.trashed.contains($0.id) } }
        groups.removeAll { $0.files.count < 2 }
        selected = []
        phase = .ready
        let failed = result.failed + skipped
        status = "\(result.trashed.count) dosya (\(formatSize(result.bytes))) Çöp Sepeti'ne taşındı."
            + (failed > 0 ? " \(failed) dosya değiştiği ya da izin olmadığı için atlandı." : "")
    }
}

struct FilesView: View {
    @ObservedObject var model: FilesModel

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(icon: Feature.files.icon, colors: [.purple, .indigo], title: "Büyük ve Kopya Dosyalar",
                       caption: "İndirilenler, Masaüstü, Belgeler, Filmler, Müzik ve Resimler taranır. Hiçbir şey kendiliğinden silinmez.",
                       refreshDisabled: model.phase != .ready, refresh: model.scan)
            SegmentBar(items: FilesModel.Page.allCases.map(\.rawValue), selected: model.page.rawValue) {
                model.page = FilesModel.Page(rawValue: $0) ?? .large
            }
            .padding(.horizontal, 16).padding(.bottom, 12)
            Divider()
            content
            Divider()
            footer
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.phase == .scanning || model.phase == .idle {
            VStack(spacing: 10) {
                Spacer()
                ProgressView()
                Text("Taranıyor… Kopyaları karşılaştırmak biraz sürebilir.").font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else if model.visibleFiles.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "checkmark.seal.fill").font(.system(size: 40)).foregroundStyle(.green)
                Text("Burada gösterilecek dosya yok.").foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            List {
                if model.page == .duplicates {
                    ForEach(model.groups) { group in
                        Section("\(group.files.count) aynı dosya · her biri \(formatSize(group.size))") {
                            ForEach(group.files, content: row)
                        }
                    }
                } else {
                    ForEach(model.visibleFiles, content: row)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: false))
            .disabled(model.phase == .trashing)
        }
    }

    private func row(_ file: FileItem) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { model.selected.contains(file.id) }, set: { model.setSelected(file, $0) }))
                .labelsHidden()
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.id)).resizable().frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.url.lastPathComponent).font(.system(size: 13, weight: .medium))
                    .lineLimit(1).truncationMode(.middle)
                Text(detail(file)).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if file.inCloud { Image(systemName: "icloud").foregroundStyle(.secondary).help("iCloud'da da duruyor") }
            Text(formatSize(file.size)).font(.system(size: 12, weight: .medium)).monospacedDigit()
            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless).help("Finder'da göster")
        }
        .padding(.vertical, 3)
    }

    private func detail(_ file: FileItem) -> String {
        guard let date = file.lastUsed else { return file.displayPath }
        return "\(file.displayPath) · son açılma \(date.formatted(date: .abbreviated, time: .omitted))"
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if model.page == .duplicates {
                Button("Fazla Kopyaları Seç") { model.selectExtraCopies() }
                    .help("Her gruptaki en eski dosyayı bırakır")
                    .disabled(model.groups.isEmpty || model.phase != .ready)
            }
            Text(model.selected.isEmpty ? model.status ?? "Seçili dosya yok"
                 : "\(model.selected.count) dosya · \(formatSize(model.selectedBytes))")
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Spacer()
            if model.phase == .trashing { ProgressView().controlSize(.small) }
            Button("Çöpe Taşı") { model.trashSelected() }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .disabled(model.selected.isEmpty || model.phase != .ready)
        }
        .padding(12)
    }
}
