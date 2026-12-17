import AppKit
import SwiftUI

final class CleanerWindowController: AppWindowController {
    static let shared = CleanerWindowController()
    private let model = CleanerModel()

    private init() {
        super.init(Spec(title: "Sistem Temizliği", size: NSSize(width: 720, height: 560),
                        minSize: NSSize(width: 600, height: 440), resizable: true))
    }

    override func makeContent() -> AnyView { AnyView(CleanerView(model: model)) }
    override func didShow() { if model.phase == .idle { model.scan() } }
}

final class CleanerModel: ObservableObject {
    enum Phase { case idle, scanning, results, cleaning }

    @Published var phase: Phase = .idle
    @Published var categories: [JunkCategory] = []
    @Published var expanded: Set<String> = []
    @Published var status: String?
    @Published var freedTotal: Int64 = 0

    private let trash: TrashControl

    init(trash: TrashControl = SystemServices.live.trash) {
        self.trash = trash
    }

    var total: Int64 { categories.reduce(0) { $0 + $1.size } }
    var selectedSize: Int64 { categories.reduce(0) { $0 + $1.selectedSize } }
    var selectedCount: Int { categories.reduce(0) { $0 + $1.items.filter(\.selected).count } }
    var allSelected: Bool { !categories.isEmpty && categories.allSatisfy(\.allSelected) }

    func scan() {
        phase = .scanning
        status = nil
        Background.run(JunkScanner.scan) { [weak self] result in
            self?.categories = result
            self?.phase = .results
        }
    }

    func toggleExpanded(_ id: String) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }

    func setCategory(_ id: String, _ on: Bool) {
        guard let c = categories.firstIndex(where: { $0.id == id }) else { return }
        for i in categories[c].items.indices { categories[c].items[i].selected = on }
    }

    func setItem(_ catID: String, _ itemID: String, _ on: Bool) {
        guard let c = categories.firstIndex(where: { $0.id == catID }),
              let i = categories[c].items.firstIndex(where: { $0.id == itemID }) else { return }
        categories[c].items[i].selected = on
    }

    func toggleSelectAll() {
        let target = !allSelected
        for c in categories.indices {
            for i in categories[c].items.indices { categories[c].items[i].selected = target }
        }
    }

    func clean() {
        let items = categories.flatMap { $0.items }.filter(\.selected)
        guard !items.isEmpty else { return }
        guard Alerts.confirm("\(items.count) öğe temizlensin mi?",
                             "Seçilen dosyalar (\(formatSize(selectedSize))) Çöp Sepeti'ne taşınacak. Yer açılması için ardından çöpü boşaltman gerekir.",
                             confirm: "Temizle") else { return }

        phase = .cleaning
        Background.run({ JunkScanner.clean(items) }) { [weak self] r in
            guard let self else { return }
            for c in categories.indices {
                categories[c].items.removeAll { r.trashed.contains($0.id) }
            }
            categories.removeAll { $0.items.isEmpty }
            freedTotal += r.freed
            phase = .results
            status = r.failed == 0
                ? "\(formatSize(r.freed)) Çöp Sepeti'ne taşındı."
                : "\(formatSize(r.freed)) taşındı, \(r.failed) öğe taşınamadı (kullanımda olabilir)."
        }
    }

    func emptyTrash() {
        guard Alerts.confirm("Çöp sepeti boşaltılsın mı?",
                             "Çöp Sepeti'ndeki TÜM öğeler kalıcı olarak silinecek. Bu işlem geri alınamaz.",
                             confirm: "Boşalt") else { return }
        Background.run(trash.empty) { [weak self] error in
            self?.status = error.map { "Hata: \($0)" } ?? "Çöp sepeti boşaltıldı, yer açıldı."
            self?.freedTotal = 0
        }
    }
}

struct CleanerView: View {
    @ObservedObject var model: CleanerModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
            Divider()
            footer
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [.mint, .teal], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "wand.and.stars").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                if model.phase == .scanning {
                    Text("Taranıyor…").font(.title3.weight(.semibold))
                    Text("Önbellekler, günlükler ve geçici dosyalar inceleniyor").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(model.categories.isEmpty ? "Temizlenecek bir şey yok" : "\(formatSize(model.total)) temizlenebilir")
                        .font(.title3.weight(.semibold))
                    Text("Yalnızca yeniden oluşturulabilen dosyalar. Kişisel dosyalara ve Google verilerine dokunulmaz.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button { model.scan() } label: { Label("Yeniden Tara", systemImage: "arrow.clockwise") }
                .disabled(model.phase == .scanning || model.phase == .cleaning)
        }
        .padding(16)
    }

    @ViewBuilder
    private var content: some View {
        if model.phase == .scanning {
            VStack { Spacer(); ProgressView(); Spacer() }.frame(maxWidth: .infinity)
        } else if model.categories.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "checkmark.seal.fill").font(.system(size: 40)).foregroundStyle(.green)
                Text(model.status ?? "Mac'in temiz görünüyor.").foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            List {
                ForEach(model.categories) { cat in
                    categoryRow(cat)
                    if model.expanded.contains(cat.id) {
                        ForEach(cat.items) { item in itemRow(cat, item) }
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: false))
        }
    }

    private func categoryRow(_ cat: JunkCategory) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { cat.allSelected }, set: { model.setCategory(cat.id, $0) }))
                .labelsHidden()
            Image(systemName: cat.icon).foregroundStyle(.teal).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(cat.title).font(.system(size: 13, weight: .semibold))
                Text(cat.info).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text("\(cat.items.count) öğe").font(.system(size: 11)).foregroundStyle(.secondary)
            Text(formatSize(cat.size)).font(.system(size: 12, weight: .medium)).monospacedDigit()
                .frame(width: 72, alignment: .trailing)
            Button { model.toggleExpanded(cat.id) } label: {
                Image(systemName: model.expanded.contains(cat.id) ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold)).frame(width: 20, height: 20)
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }

    private func itemRow(_ cat: JunkCategory, _ item: JunkItem) -> some View {
        HStack(spacing: 8) {
            Toggle("", isOn: Binding(get: { item.selected }, set: { model.setItem(cat.id, item.id, $0) }))
                .labelsHidden()
            Text(item.displayPath).font(.system(size: 11)).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(formatSize(item.size)).font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.leading, 30)
        .contextMenu {
            Button("Finder'da Göster") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if !model.categories.isEmpty {
                Button(model.allSelected ? "Seçimi Kaldır" : "Hepsini Seç") { model.toggleSelectAll() }
                Text(model.selectedCount == 0 ? "Seçili öğe yok"
                     : "\(model.selectedCount) öğe · \(formatSize(model.selectedSize))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let s = model.status, !model.categories.isEmpty {
                Text(s).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if model.phase == .cleaning { ProgressView().controlSize(.small) }
            if model.freedTotal > 0 {
                Button("Çöpü Boşalt") { model.emptyTrash() }
            }
            Button { model.clean() } label: { Text("Temizle").frame(width: 70) }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .disabled(model.selectedCount == 0 || model.phase != .results)
        }
        .padding(12)
    }
}
