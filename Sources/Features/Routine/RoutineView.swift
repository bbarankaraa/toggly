import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class RoutineUI: ObservableObject {
    static let shared = RoutineUI()

    enum Tab: String, CaseIterable { case day = "Gün", week = "Hafta", month = "Ay" }
    enum Schedule: String, CaseIterable {
        case once = "Sadece bu gün", everyday = "Her gün", weekdays = "Hafta içi", custom = "Seçili günler"
    }

    @Published var tab: Tab = .day
    @Published var day = Day.today
    @Published var weekStart: String?
    @Published var newTitle = ""
    @Published var schedule: Schedule = .everyday
    @Published var customDays: Set<Int> = []
    @Published var dragging: UUID?
    @Published var editingID: UUID?

    func resetToToday() { day = Day.today; weekStart = nil; dragging = nil; editingID = nil }
}

struct RoutineView: View {
    @ObservedObject var store = RoutineStore.shared
    @ObservedObject var ui = RoutineUI.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SegmentBar(items: RoutineUI.Tab.allCases.map(\.rawValue),
                       selected: ui.tab.rawValue) { ui.tab = RoutineUI.Tab(rawValue: $0)! }
            switch ui.tab {
            case .day: DayPage(store: store, ui: ui)
            case .week: WeekPage(store: store, ui: ui)
            case .month: MonthPage(store: store)
            }
        }
    }
}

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

struct NavHeader: View {
    let title: String
    let subtitle: String
    let percent: Int?
    let canBack: Bool
    let canForward: Bool
    let back: () -> Void
    let forward: () -> Void
    var onTitle: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 6) {
            ChevronButton(icon: "chevron.left", enabled: canBack, action: back)
            Button { onTitle?() } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(subtitle).font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            ChevronButton(icon: "chevron.right", enabled: canForward, action: forward)
            Spacer()
            if let percent {
                Text("%\(percent)")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
    }
}

struct ChevronButton: View {
    let icon: String
    let enabled: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.primary.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.4))
        .disabled(!enabled)
    }
}

struct ThinBar: View {
    let ratio: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.07))
                Capsule().fill(Color.accentColor).frame(width: max(0, g.size.width * ratio))
            }
        }
        .frame(height: 4)
        .animation(.easeOut(duration: 0.25), value: ratio)
    }
}

struct DayPage: View {
    @ObservedObject var store: RoutineStore
    @ObservedObject var ui: RoutineUI

    private var minDay: String { Day.add(-30, to: Day.today) }
    private var maxDay: String { Day.add(30, to: Day.today) }

    var body: some View {
        let key = ui.day
        let tasks = store.tasks(on: key)
        let stat = store.stat(on: key)

        VStack(alignment: .leading, spacing: 10) {
            NavHeader(title: Day.label(key),
                      subtitle: tasks.isEmpty ? "Görev yok" : "\(stat.done)/\(stat.total) tamamlandı",
                      percent: tasks.isEmpty ? nil : stat.percent,
                      canBack: key > minDay, canForward: key < maxDay,
                      back: { ui.day = Day.add(-1, to: key) },
                      forward: { ui.day = Day.add(1, to: key) },
                      onTitle: { ui.day = Day.today })
            if !tasks.isEmpty { ThinBar(ratio: stat.ratio) }

            if tasks.isEmpty {
                Text(key < Day.today ? "Bu gün için görev yoktu." : "Aşağıdan bu güne görev ekle.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(tasks) { t in
                            TaskRow(task: t, day: key, store: store, ui: ui)
                                .onDrag {
                                    ui.dragging = t.id
                                    return NSItemProvider(object: t.id.uuidString as NSString)
                                }
                                .onDrop(of: [.text], delegate: TaskDropDelegate(target: t.id, store: store, ui: ui))
                        }
                    }
                }
                .onDrop(of: [.text], isTargeted: nil) { _ in ui.dragging = nil; return true }
                .frame(maxHeight: 250)
                .fixedSize(horizontal: false, vertical: tasks.count <= 7)
            }

            if key >= Day.today { AddTaskBar(store: store, ui: ui) }
        }
    }
}

struct TaskRow: View {
    let task: RoutineTask
    let day: String
    @ObservedObject var store: RoutineStore
    @ObservedObject var ui: RoutineUI
    @StateObject private var hover = HoverState()

    private var done: Bool { store.isDone(task.id, on: day) }
    private var editable: Bool { day <= Day.today }
    private var editing: Bool { ui.editingID == task.id }

    var body: some View {
        HStack(spacing: 9) {
            Button { store.toggle(task.id, on: day) } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(done ? Color.accentColor : Color.secondary.opacity(editable ? 0.6 : 0.3))
            }
            .buttonStyle(.plain)
            .disabled(!editable)

            if editing {
                InlineEditField(text: task.title,
                                onCommit: { store.rename(task.id, to: $0); ui.editingID = nil },
                                onCancel: { ui.editingID = nil })
            } else {
                Text(task.title)
                    .font(.system(size: 12))
                    .strikethrough(done, color: .secondary)
                    .foregroundStyle(done ? Color.secondary : Color.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if hover.on {
                    Text(task.scheduleText).font(.system(size: 9.5)).foregroundStyle(.tertiary)
                    Button { ui.editingID = task.id } label: {
                        Image(systemName: "pencil").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .help("Yeniden adlandır")
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color.primary.opacity(ui.dragging == task.id ? 0.10 : (hover.on || editing ? 0.06 : 0))))
        .contentShape(Rectangle())
        .onTapGesture { if !editing { store.toggle(task.id, on: day) } }
        .onHover { hover.on = $0 }
        .animation(.easeOut(duration: 0.15), value: done)
        .contextMenu {
            Button("Yeniden Adlandır") { ui.editingID = task.id }
            Divider()
            Button(task.onceDay != nil ? "Görevi Sil" : "Bu Günden İtibaren Kaldır", role: .destructive) {
                store.remove(task.id, from: day)
            }
        }
    }
}

struct TaskDropDelegate: DropDelegate {
    let target: UUID
    let store: RoutineStore
    let ui: RoutineUI

    func dropEntered(info: DropInfo) {
        guard let dragged = ui.dragging, dragged != target else { return }
        withAnimation(.easeInOut(duration: 0.15)) { store.move(dragged, to: target) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { ui.dragging = nil; return true }
    func dropExited(info: DropInfo) {}
}

struct InlineEditField: NSViewRepresentable {
    let text: String
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField(string: text)
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.font = .systemFont(ofSize: 12)
        f.lineBreakMode = .byTruncatingTail
        f.delegate = context.coordinator
        DispatchQueue.main.async {
            f.window?.makeFirstResponder(f)
            f.currentEditor()?.selectAll(nil)
        }
        return f
    }

    func updateNSView(_ nsView: NSTextField, context: Context) { context.coordinator.parent = self }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: InlineEditField
        private var finished = false
        init(_ p: InlineEditField) { parent = p }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            if sel == #selector(NSResponder.cancelOperation(_:)) {
                finished = true; parent.onCancel(); return true
            }
            if sel == #selector(NSResponder.insertNewline(_:)) {
                finished = true; parent.onCommit((control as? NSTextField)?.stringValue ?? ""); return true
            }
            return false
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard !finished else { return }
            finished = true
            parent.onCommit((obj.object as? NSTextField)?.stringValue ?? "")
        }
    }
}

struct AddTaskBar: View {
    @ObservedObject var store: RoutineStore
    @ObservedObject var ui: RoutineUI

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                TextField("Görev ekle…", text: $ui.newTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .onSubmit(add)
                Menu {
                    ForEach(RoutineUI.Schedule.allCases, id: \.self) { s in
                        Button(s.rawValue) { ui.schedule = s }
                    }
                } label: {
                    Text(ui.schedule.rawValue).font(.system(size: 10.5))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))

            if ui.schedule == .custom {
                HStack(spacing: 4) {
                    ForEach(Day.mondayFirst, id: \.self) { d in
                        let on = ui.customDays.contains(d)
                        Button {
                            if on { ui.customDays.remove(d) } else { ui.customDays.insert(d) }
                        } label: {
                            Text(Day.shortName[d]!).font(.system(size: 10, weight: on ? .semibold : .regular))
                                .frame(maxWidth: .infinity).padding(.vertical, 4)
                                .background(Capsule().fill(on ? Color.accentColor : Color.primary.opacity(0.05)))
                                .foregroundStyle(on ? Color.white : Color.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Text(ui.schedule == .once ? "Yalnızca \(Day.label(ui.day).lowercased()) için eklenir."
                 : "\(Day.label(ui.day)) ve sonrası için eklenir; önceki günler etkilenmez.")
                .font(.system(size: 9.5)).foregroundStyle(.tertiary)
        }
    }

    private func add() {
        let days: Set<Int>?
        switch ui.schedule {
        case .once: days = nil
        case .everyday: days = Set(1...7)
        case .weekdays: days = [2, 3, 4, 5, 6]
        case .custom:
            guard !ui.customDays.isEmpty else { NSSound.beep(); return }
            days = ui.customDays
        }
        store.add(title: ui.newTitle, days: days, from: ui.day)
        ui.newTitle = ""
    }
}

struct WeekPage: View {
    @ObservedObject var store: RoutineStore
    @ObservedObject var ui: RoutineUI

    var body: some View {
        let current = store.weekStart(of: Day.today)
        let start = ui.weekStart ?? current
        let days = store.weekDays(startingAt: start)
        let stat = store.stat(days: days)
        let isCurrent = start == current
        let minStart = Day.add(-RoutineStore.keepDays + 7, to: Day.today)

        VStack(alignment: .leading, spacing: 12) {
            NavHeader(title: "\(Day.short(days.first!)) – \(Day.short(days.last!))",
                      subtitle: isCurrent ? "Bu hafta · \(stat.done)/\(stat.total)" : "\(stat.done)/\(stat.total) tamamlandı",
                      percent: stat.total == 0 ? nil : stat.percent,
                      canBack: start > minStart, canForward: !isCurrent,
                      back: { ui.weekStart = Day.add(-7, to: start) },
                      forward: { let n = Day.add(7, to: start); ui.weekStart = n == current ? nil : n },
                      onTitle: { ui.weekStart = nil })

            HStack(alignment: .bottom, spacing: 6) {
                ForEach(days, id: \.self) { k in
                    let s = store.stat(on: k)
                    let future = k > Day.today
                    VStack(spacing: 4) {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.primary.opacity(0.06))
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.accentColor.opacity(future ? 0 : 0.9))
                                .frame(height: max(s.total == 0 ? 0 : 3, 56 * s.ratio))
                        }
                        .frame(height: 56)
                        Text(Day.shortName[Day.weekday(k)]!)
                            .font(.system(size: 9.5, weight: k == Day.today ? .bold : .regular))
                            .foregroundStyle(k == Day.today ? Color.primary : Color.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .opacity(future ? 0.45 : 1)
                    .help(s.total == 0 ? Day.short(k) : "\(Day.short(k)): %\(s.percent) (\(s.done)/\(s.total))")
                }
            }

            TaskBreakdown(rows: store.perTask(days: days))

            if isCurrent {
                HStack {
                    Text("Hafta \(Day.short(store.anchor)) gününden itibaren 7 günlük")
                        .font(.system(size: 9.5)).foregroundStyle(.tertiary)
                    Spacer()
                    Button("Bugünden başla") { confirmRestart() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                        .disabled(store.anchor == Day.today)
                        .opacity(store.anchor == Day.today ? 0.4 : 1)
                }
            }
        }
    }

    private func confirmRestart() {
        if Alerts.confirm("Hafta bugünden başlasın mı?",
                          "Önceki günler ayrı bir haftada kalır. Bundan sonra her 7 günde bir yeni hafta başlar. Görevlerin ve işaretlerin değişmez.",
                          confirm: "Bugünden Başlat", style: .informational) {
            store.startWeekToday()
            ui.weekStart = nil
        }
    }
}

struct TaskBreakdown: View {
    let rows: [(task: RoutineTask, stat: RoutineStore.Stat)]
    var showCount = true

    var body: some View {
        if rows.isEmpty {
            Text("Henüz analiz edilecek görev yok.").font(.system(size: 11)).foregroundStyle(.secondary)
        } else {
            ScrollView {
                VStack(spacing: 7) {
                    ForEach(rows, id: \.task.id) { r in
                        HStack(spacing: 8) {
                            Text(r.task.title).font(.system(size: 11)).lineLimit(1)
                            Spacer(minLength: 6)
                            ThinBar(ratio: r.stat.ratio).frame(width: 60)
                            Text(showCount ? "\(r.stat.done)/\(r.stat.total)" : "%\(r.stat.percent)")
                                .font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
                                .frame(width: 30, alignment: .trailing)
                        }
                    }
                }
            }
            .frame(maxHeight: 170)
            .fixedSize(horizontal: false, vertical: rows.count <= 7)
        }
    }
}

struct MonthPage: View {
    @ObservedObject var store: RoutineStore

    var body: some View {
        let days = store.last30Days
        let stat = store.stat(days: days)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Son 30 gün").font(.system(size: 13, weight: .semibold))
                    Text("\(stat.done)/\(stat.total) tamamlandı").font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer()
                if stat.total > 0 {
                    Text("%\(stat.percent)").font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 10), spacing: 4) {
                ForEach(days, id: \.self) { k in
                    let s = store.stat(on: k)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(s.total == 0 ? Color.primary.opacity(0.06)
                              : Color.accentColor.opacity(0.15 + 0.85 * s.ratio))
                        .aspectRatio(1, contentMode: .fit)
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(k == Day.today ? Color.primary.opacity(0.5) : .clear, lineWidth: 1))
                        .help(s.total == 0 ? Day.short(k) : "\(Day.short(k)): %\(s.percent) (\(s.done)/\(s.total))")
                }
            }

            TaskBreakdown(rows: store.perTask(days: days).sorted { $0.stat.ratio > $1.stat.ratio }, showCount: false)

            Text("1 aydan eski kayıtlar otomatik silinir.").font(.system(size: 9.5)).foregroundStyle(.tertiary)
        }
    }
}
