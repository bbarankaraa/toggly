import Foundation

enum Day {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "tr_TR")
        c.timeZone = .current
        return c
    }()

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.calendar = cal
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func key(_ date: Date) -> String { fmt.string(from: date) }
    static func date(_ key: String) -> Date { fmt.date(from: key).map { cal.startOfDay(for: $0) } ?? Date() }
    static var today: String { key(Date()) }

    static func add(_ n: Int, to key: String) -> String {
        Self.key(cal.date(byAdding: .day, value: n, to: date(key))!)
    }

    static func diff(_ a: String, _ b: String) -> Int {
        cal.dateComponents([.day], from: date(a), to: date(b)).day ?? 0
    }

    static func weekday(_ key: String) -> Int { cal.component(.weekday, from: date(key)) }

    static let mondayFirst = [2, 3, 4, 5, 6, 7, 1]
    static let shortName = [1: "Paz", 2: "Pzt", 3: "Sal", 4: "Çar", 5: "Per", 6: "Cum", 7: "Cmt"]

    static func label(_ key: String) -> String {
        switch diff(today, key) {
        case 0: return "Bugün"
        case -1: return "Dün"
        case 1: return "Yarın"
        default:
            let f = DateFormatter()
            f.locale = Locale(identifier: "tr_TR")
            f.dateFormat = "d MMM EEE"
            return f.string(from: date(key))
        }
    }

    static func short(_ key: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMM"
        return f.string(from: date(key))
    }
}

struct RoutineTask: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var days: Set<Int> = []
    var onceDay: String?
    var start: String
    var end: String?

    func applies(to key: String) -> Bool {
        if let o = onceDay { return o == key }
        guard key >= start else { return false }
        if let e = end, key >= e { return false }
        return days.contains(Day.weekday(key))
    }

    var scheduleText: String {
        if onceDay != nil { return "Tek gün" }
        if days.count == 7 { return "Her gün" }
        if days == [2, 3, 4, 5, 6] { return "Hafta içi" }
        if days == [1, 7] { return "Hafta sonu" }
        return Day.mondayFirst.filter(days.contains).compactMap { Day.shortName[$0] }.joined(separator: " ")
    }
}

struct RoutineData: Codable {
    var tasks: [RoutineTask] = []
    var done: [String: [UUID]] = [:]
    var weekAnchor: String?
}

final class RoutineStore: ObservableObject {
    static let shared = RoutineStore()

    static let keepDays = 35

    @Published private(set) var data: RoutineData { didSet { save() } }
    private let key = "routineData"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.data(forKey: key),
           let d = try? JSONDecoder().decode(RoutineData.self, from: raw) {
            data = d
        } else {
            data = RoutineData()
        }
        if data.weekAnchor == nil {
            let t = Day.today
            let offset = (Day.weekday(t) + 5) % 7
            data.weekAnchor = Day.add(-offset, to: t)
        }
        prune()
    }

    private let defaults: UserDefaults

    private func save() {
        if let raw = try? JSONEncoder().encode(data) { defaults.set(raw, forKey: key) }
    }

    func prune(today: String = Day.today) {
        let cutoff = Day.add(-Self.keepDays, to: today)
        var d = data
        d.done = d.done.filter { $0.key >= cutoff }
        d.tasks.removeAll { t in
            if let o = t.onceDay { return o < cutoff }
            if let e = t.end { return e <= cutoff }
            return false
        }
        if d.done != data.done || d.tasks != data.tasks { data = d }
    }

    func tasks(on key: String) -> [RoutineTask] { data.tasks.filter { $0.applies(to: key) } }

    func isDone(_ id: UUID, on key: String) -> Bool { data.done[key]?.contains(id) ?? false }

    func toggle(_ id: UUID, on key: String) {
        guard key <= Day.today else { return }
        var list = data.done[key] ?? []
        if let i = list.firstIndex(of: id) { list.remove(at: i) } else { list.append(id) }
        data.done[key] = list.isEmpty ? nil : list
    }

    func add(title: String, days: Set<Int>?, from key: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if let days {
            guard !days.isEmpty else { return }
            data.tasks.append(RoutineTask(title: t, days: days, start: key))
        } else {
            data.tasks.append(RoutineTask(title: t, onceDay: key, start: key))
        }
    }

    func remove(_ id: UUID, from key: String) {
        guard let i = data.tasks.firstIndex(where: { $0.id == id }) else { return }
        let t = data.tasks[i]
        if t.onceDay != nil || key <= t.start {
            data.tasks.remove(at: i)
            for (k, ids) in data.done where k >= key { data.done[k] = ids.filter { $0 != id }.nilIfEmpty }
        } else {
            data.tasks[i].end = key
            for (k, ids) in data.done where k >= key { data.done[k] = ids.filter { $0 != id }.nilIfEmpty }
        }
    }

    func rename(_ id: UUID, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = data.tasks.firstIndex(where: { $0.id == id }) else { return }
        data.tasks[i].title = t
    }

    func move(_ id: UUID, to target: UUID) {
        guard id != target,
              let from = data.tasks.firstIndex(where: { $0.id == id }),
              let to = data.tasks.firstIndex(where: { $0.id == target }) else { return }
        var list = data.tasks
        let item = list.remove(at: from)
        list.insert(item, at: to)
        data.tasks = list
    }

    func startWeekToday() { data.weekAnchor = Day.today }

    var anchor: String { data.weekAnchor ?? Day.today }

    func weekStart(of key: String) -> String {
        let d = Day.diff(anchor, key)
        let index = Int((Double(d) / 7).rounded(.down))
        return Day.add(index * 7, to: anchor)
    }

    func weekDays(startingAt start: String) -> [String] { (0..<7).map { Day.add($0, to: start) } }

    struct Stat { var done = 0; var total = 0
        var ratio: Double { total == 0 ? 0 : Double(done) / Double(total) }
        var percent: Int { Int((ratio * 100).rounded()) }
    }

    func stat(on key: String) -> Stat {
        let ts = tasks(on: key)
        return Stat(done: ts.filter { isDone($0.id, on: key) }.count, total: ts.count)
    }

    func stat(days: [String]) -> Stat {
        days.filter { $0 <= Day.today }.reduce(Stat()) { acc, k in
            let s = stat(on: k); return Stat(done: acc.done + s.done, total: acc.total + s.total)
        }
    }

    func perTask(days: [String]) -> [(task: RoutineTask, stat: Stat)] {
        let past = days.filter { $0 <= Day.today }
        return data.tasks.compactMap { t in
            let planned = past.filter { t.applies(to: $0) }
            guard !planned.isEmpty else { return nil }
            return (t, Stat(done: planned.filter { isDone(t.id, on: $0) }.count, total: planned.count))
        }
    }

    var last30Days: [String] { (0..<30).reversed().map { Day.add(-$0, to: Day.today) } }
}

private extension Array {
    var nilIfEmpty: Self? { isEmpty ? nil : self }
}
