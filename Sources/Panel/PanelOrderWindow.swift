import AppKit
import SwiftUI

final class PanelOrderWindowController: AppWindowController {
    static let shared = PanelOrderWindowController()
    private let model = PanelOrderModel()

    private init() {
        super.init(Spec(title: "Paneli Özelleştir", size: NSSize(width: 620, height: 500), closesMenuPanel: false))
    }

    override func makeContent() -> AnyView {
        AnyView(PanelOrderView(model: model) { [weak self] in self?.close() })
    }
    override func willShow() { model.load() }
}

final class PanelOrderModel: ObservableObject {
    @Published var visible: [Feature] = []
    @Published var removed: [Feature] = []
    private let settings = AppSettings.shared

    var changed: Bool {
        visible != settings.visibleFeatures || Set(removed.map(\.rawValue)) != settings.hiddenFeatures
    }

    func load() {
        visible = settings.visibleFeatures
        removed = settings.featureOrder.filter { !settings.isVisible($0) }
    }

    func move(from: IndexSet, to: Int) { visible.move(fromOffsets: from, toOffset: to) }

    func remove(_ f: Feature) {
        visible.removeAll { $0 == f }
        removed.append(f)
    }

    func restore(_ f: Feature) {
        removed.removeAll { $0 == f }
        visible.append(f)
    }

    func resetToDefault() { visible = Feature.allCases; removed = [] }

    func save() {
        settings.featureOrder = visible + removed
        settings.hiddenFeatures = Set(removed.map(\.rawValue))
    }
}

struct PanelOrderView: View {
    @ObservedObject var model: PanelOrderModel
    @ObservedObject var settings = AppSettings.shared
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                list
                Divider()
                preview
            }
            Divider()
            footer
        }
        .frame(width: 620, height: 500)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Kutucukları düzenle")
                .font(.headline)
            Text("Sürükleyerek sırala, − ile kaldır, + ile geri ekle.")
                .font(.caption).foregroundStyle(.secondary)
            List {
                Section("Panelde") {
                    ForEach(model.visible) { f in
                        row(f, removed: false)
                    }
                    .onMove { model.move(from: $0, to: $1) }
                }
                if !model.removed.isEmpty {
                    Section("Kaldırılanlar") {
                        ForEach(model.removed) { f in row(f, removed: true) }
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: false))
            .animation(.easeInOut(duration: 0.2), value: model.visible)
        }
        .padding(16)
        .frame(width: 320)
    }

    private func row(_ f: Feature, removed: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .opacity(removed ? 0 : 1)
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(f.tint.opacity(0.15))
                Image(systemName: f.icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(f.tint)
            }
            .frame(width: 24, height: 24)
            Text(f.title).foregroundStyle(removed ? .secondary : .primary)
            Spacer()
            Button {
                if removed { model.restore(f) } else { model.remove(f) }
            } label: {
                Image(systemName: removed ? "plus.circle.fill" : "minus.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(removed ? Color.green : Color.red.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help(removed ? "Panele geri ekle" : "Panelden kaldır")
        }
        .padding(.vertical, 2)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Önizleme").font(.headline)
            Text("Kaydet'e basınca panel böyle görünecek.")
                .font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(model.visible) { f in
                    VStack(spacing: 4) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(f.tint.opacity(0.15))
                            Image(systemName: f.icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(f.tint)
                        }
                        .frame(width: 22, height: 22)
                        Text(f.panelTitle).font(.system(size: 9, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.03)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            .animation(.easeInOut(duration: 0.2), value: model.visible)
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity)
    }

    private var footer: some View {
        HStack {
            Button("Varsayılana Dön") { model.resetToDefault() }
            Spacer()
            Button("Vazgeç") { close() }
                .keyboardShortcut(.cancelAction)
            Button("Kaydet") { model.save(); close() }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.changed)
        }
        .padding(12)
    }
}
