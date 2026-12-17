import AppKit
import SwiftUI

struct DashboardView: View {
    @ObservedObject var state: PanelState
    @ObservedObject var settings = AppSettings.shared
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            SegmentBar(items: PanelPage.allCases.map(\.rawValue), selected: state.page.rawValue) {
                state.page = PanelPage(rawValue: $0) ?? .controls
            }

            if state.page == .routine {
                RoutineView()
            } else if settings.visibleFeatures.isEmpty {
                Text("Tüm özellikler gizli. Ayarlar'dan açabilirsin.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 20)
            } else {
                LazyVGrid(columns: columns, spacing: settings.compactPanel ? 6 : 8) {
                    ForEach(settings.visibleFeatures) { feature in
                        Tile(model: state.tile(for: feature)) { state.perform(feature) }
                    }
                }
            }

            if let msg = state.message, state.page == .controls {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 10))
                    Text(msg).font(.system(size: 11, weight: .medium)).lineLimit(2)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .frame(maxWidth: .infinity)
                .background(Capsule().fill(Color.primary.opacity(0.05)))
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .padding(12)
        .frame(width: 300)
        .animation(.easeOut(duration: 0.18), value: state.message)
        .onAppear { state.refresh() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text("Toggly").font(.system(size: 13, weight: .semibold))
                Text("Hızlı kontroller").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer()
            if state.busy { ProgressView().controlSize(.mini).padding(.trailing, 2) }
            HeaderIconButton(icon: "gearshape.fill", help: "Ayarlar") {
                SettingsWindowController.shared.show()
            }
            HeaderIconButton(icon: "power", help: "Toggly'den Çık") {
                NSApp.terminate(nil)
            }
        }
    }
}
