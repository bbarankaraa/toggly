import SwiftUI

struct ToolHeader: View {
    let icon: String
    let colors: [Color]
    let title: String
    let caption: String
    let refreshDisabled: Bool
    let refresh: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title3.weight(.semibold))
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: refresh) { Image(systemName: "arrow.clockwise") }
                .help("Yenile")
                .disabled(refreshDisabled)
        }
        .padding(16)
    }
}
