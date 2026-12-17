import SwiftUI

final class HoverState: ObservableObject { @Published var on = false }

struct HeaderIconButton: View {
    let icon: String
    let help: String
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hover.on ? Color.primary : Color.secondary)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.primary.opacity(hover.on ? 0.10 : 0.05)))
        }
        .buttonStyle(PressStyle())
        .help(help)
        .onHover { hover.on = $0 }
    }
}

struct Tile: View {
    let model: TileModel
    let action: () -> Void
    @StateObject private var hover = HoverState()
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        let compact = settings.compactPanel
        let (icon, title, subtitle, active, tint) = (model.icon, model.title, model.subtitle, model.active, model.tint)
        Button(action: action) {
            VStack(spacing: compact ? 4 : 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(active
                              ? AnyShapeStyle(LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.7)],
                                                             startPoint: .top, endPoint: .bottom))
                              : AnyShapeStyle(tint.opacity(0.14)))
                        .shadow(color: active ? tint.opacity(0.35) : .clear, radius: 4, y: 1)
                    Image(systemName: icon)
                        .font(.system(size: compact ? 10 : 13, weight: .semibold))
                        .foregroundStyle(active ? Color.white : tint)
                }
                .frame(width: compact ? 20 : 28, height: compact ? 20 : 28)

                VStack(spacing: 1) {
                    Text(title)
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.8)
                    if !compact {
                        Text(subtitle)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, compact ? 7 : 10)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(hover.on ? 0.08 : 0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(active ? tint.opacity(0.35) : Color.primary.opacity(0.06), lineWidth: 0.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .onHover { hover.on = $0 }
        .animation(.easeOut(duration: 0.12), value: hover.on)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
