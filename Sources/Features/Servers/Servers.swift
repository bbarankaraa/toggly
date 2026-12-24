import Darwin
import Foundation

struct ProcessRecord: Equatable {
    let pid: pid_t
    let parent: pid_t
    let uid: uid_t
    let started: Date
    let executable: String
    let folder: String
}

struct LocalServer: Identifiable, Equatable {
    var processes: [ProcessRecord]
    var ports: [Int]
    var kind: String
    var isDatabase: Bool
    var openToNetwork: Bool

    var id: pid_t { processes[0].pid }
    var folder: String { processes[0].folder }
    var started: Date { processes.map(\.started).min() ?? Date() }
    var name: String {
        let last = (folder as NSString).lastPathComponent
        return folder == "/" || last.isEmpty ? kind : last
    }
    var displayFolder: String { (folder as NSString).abbreviatingWithTildeInPath }
    var url: URL? { ports.first.flatMap { URL(string: "http://localhost:\($0)") } }
}

protocol ServerService {
    func servers() -> [LocalServer]
    func stop(_ server: LocalServer, force: Bool) -> Bool
}

enum ServerRules {
    private static let runtimes = ["node", "bun", "deno", "python", "ruby", "php", "java", "npm", "pnpm", "yarn",
                                   "dotnet", "go", "cargo", "air", "uvicorn", "gunicorn"]
    private static let databases = ["postgres", "mysqld", "mariadbd", "redis-server", "mongod", "memcached"]
    private static let frameworks = [("next", "Next.js"), ("nuxt", "Nuxt"), ("vite", "Vite"), ("astro", "Astro"),
                                     ("react-scripts", "React"), ("webpack", "Webpack"), ("expo", "Expo"),
                                     ("ng serve", "Angular"), ("manage.py", "Django"), ("flask", "Flask"),
                                     ("uvicorn", "FastAPI"), ("gunicorn", "Gunicorn"), ("rails", "Rails"),
                                     ("puma", "Rails"), ("http.server", "Python"), ("artisan", "Laravel")]

    static func listeners(_ output: String) -> [(pid: pid_t, port: Int, open: Bool)] {
        var pid: pid_t = 0
        return output.split(separator: "\n").compactMap { line in
            if line.hasPrefix("p") { pid = pid_t(line.dropFirst()) ?? 0; return nil }
            guard line.hasPrefix("n"), pid > 0, let colon = line.lastIndex(of: ":"),
                  let port = Int(line[line.index(after: colon)...]) else { return nil }
            let host = line[line.index(after: line.startIndex)..<colon]
            return (pid, port, ["*", "0.0.0.0", "[::]"].contains(host))
        }
    }

    static func isUserServer(_ executable: String) -> Bool {
        if executable.contains("/Contents/Developer/") { return true }
        let system = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/"]
        return !executable.isEmpty && !executable.contains(".app/") && !system.contains { executable.hasPrefix($0) }
    }

    static func isRuntime(_ executable: String) -> Bool {
        let name = (executable as NSString).lastPathComponent.lowercased()
        return runtimes.contains { name == $0 || name.hasPrefix($0 + "3") }
    }

    static func isDatabase(_ executable: String) -> Bool {
        databases.contains((executable as NSString).lastPathComponent.lowercased())
    }

    static func kind(command: String, executable: String) -> String {
        let words = command.split(separator: " ").map { ($0 as NSString).lastPathComponent }
        let text = words.joined(separator: " ").lowercased()
        let match = frameworks.first { key, _ in
            text.range(of: "(^|[ /])\(NSRegularExpression.escapedPattern(for: key))($|[ .:@-])",
                       options: .regularExpression) != nil
        }
        return match?.1 ?? (executable as NSString).lastPathComponent
    }

    static func age(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval / 60))
        switch minutes {
        case 0: return "az önce açıldı"
        case 1..<60: return "\(minutes) dakikadır açık"
        case 60..<1440: return "\(minutes / 60) saattir açık"
        default: return "\(minutes / 1440) gündür açık"
        }
    }
}

struct SystemServers: ServerService {
    private let stopTimeout: TimeInterval = 5

    func servers() -> [LocalServer] {
        let output = runShell("/usr/sbin/lsof", ["-nP", "-a", "-u", "\(getuid())", "-iTCP", "-sTCP:LISTEN", "-Fpn"]).1
        let listeners = Dictionary(grouping: ServerRules.listeners(output), by: \.pid)
        let records = listeners.keys.sorted().compactMap(record)
            .filter { $0.uid == getuid() && $0.pid != getpid() && ServerRules.isUserServer($0.executable) }
        let commands = commandLines(records.map(\.pid))

        var result: [LocalServer] = []
        for process in records {
            let entries = listeners[process.pid] ?? []
            let ports = Set(entries.map(\.port))
            if let i = result.firstIndex(where: { $0.folder == process.folder && !ports.isDisjoint(with: $0.ports) }) {
                result[i].processes.append(process)
                result[i].ports = Array(ports.union(result[i].ports)).sorted()
                continue
            }
            result.append(LocalServer(
                processes: [process], ports: ports.sorted(),
                kind: ServerRules.kind(command: commands[process.pid] ?? "", executable: process.executable),
                isDatabase: ServerRules.isDatabase(process.executable), openToNetwork: entries.contains(where: \.open)))
        }
        return result.sorted { $0.started < $1.started }
    }

    func stop(_ server: LocalServer, force: Bool) -> Bool {
        var targets = server.processes
        for process in server.processes where !server.isDatabase { targets += launchers(of: process) }
        targets = targets.filter(isSame)
        for target in targets { kill(target.pid, force ? SIGKILL : SIGTERM) }
        let deadline = Date().addingTimeInterval(stopTimeout)
        while Date() < deadline {
            if !server.processes.contains(where: isSame) { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return !server.processes.contains(where: isSame)
    }

    private func launchers(of process: ProcessRecord) -> [ProcessRecord] {
        var result: [ProcessRecord] = []
        var current = process
        while let parent = record(current.parent), parent.pid > 1, parent.uid == process.uid,
              parent.folder == process.folder, ServerRules.isUserServer(parent.executable),
              ServerRules.isRuntime(parent.executable) {
            result.append(parent)
            current = parent
        }
        return result
    }

    private func isSame(_ process: ProcessRecord) -> Bool {
        record(process.pid).map { $0.started == process.started && $0.executable == process.executable } ?? false
    }

    private func record(_ pid: pid_t) -> ProcessRecord? {
        var info = proc_bsdinfo()
        let infoSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, infoSize) == infoSize,
              info.pbi_status != UInt32(SZOMB) else { return nil }
        var path = [CChar](repeating: 0, count: 4096)
        proc_pidpath(pid, &path, UInt32(path.count))
        var vnode = proc_vnodepathinfo()
        proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &vnode, Int32(MemoryLayout<proc_vnodepathinfo>.size))
        let folder = withUnsafeBytes(of: &vnode.pvi_cdir.vip_path) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        let started = Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
        return ProcessRecord(pid: pid, parent: pid_t(info.pbi_ppid), uid: info.pbi_uid,
                             started: Date(timeIntervalSince1970: started),
                             executable: String(cString: path), folder: folder.isEmpty ? "/" : folder)
    }

    private func commandLines(_ pids: [pid_t]) -> [pid_t: String] {
        guard !pids.isEmpty else { return [:] }
        let list = pids.map(String.init).joined(separator: ",")
        let output = runShell("/bin/ps", ["-ww", "-o", "pid=,command=", "-p", list]).1
        return output.split(separator: "\n").reduce(into: [:]) { result, line in
            let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            if parts.count == 2, let pid = pid_t(parts[0]) { result[pid] = String(parts[1]) }
        }
    }
}
