import SwiftUI

struct SegmentBar: View {
    let items: [String]
    let selected: String
    let onSelect: (String) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { item in
                Button { onSelect(item) } label: {
                    Text(item)
                        .font(.system(size: 11, weight: item == selected ? .semibold : .regular))
                        .foregroundStyle(item == selected ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(item == selected ? Color.primary.opacity(0.10) : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.primary.opacity(0.04)))
        .animation(.easeOut(duration: 0.15), value: selected)
    }
}
