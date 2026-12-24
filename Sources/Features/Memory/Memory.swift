import AppKit
import Darwin

struct MemoryApp: Identifiable {
    let id: pid_t
    let name: String
    let bundleID: String
    let bundlePath: String
    let icon: NSImage?
    let inMenuBar: Bool
    var bytes: Int64 = 0
    var selected = false
}

enum MemoryPressure: Int32 {
    case normal = 1, warning = 2, critical = 4

    static var current: MemoryPressure {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .normal }
        return MemoryPressure(rawValue: level) ?? .normal
    }
}

struct MemoryUsage {
    var used: Int64
    var total: Int64
    var pressure: MemoryPressure = .normal
    var ratio: Double { total > 0 ? min(1, Double(used) / Double(total)) : 0 }
}

struct MemorySnapshot {
    var usage: MemoryUsage
    var apps: [MemoryApp]
}

struct CloseResult {
    var closed: Set<pid_t>
    var remaining: Set<pid_t>
}

protocol MemoryService {
    func snapshot() -> MemorySnapshot
    func close(_ pids: [pid_t]) -> CloseResult
}

enum MemoryRules {
    private static let essentialIDs: Set<String> = [
        "com.apple.finder", "com.apple.dock", "com.apple.loginwindow", "com.apple.systemuiserver"
    ]

    static func isCandidate(bundleID: String, path: String, regular: Bool, ownID: String?) -> Bool {
        guard bundleID != ownID, !essentialIDs.contains(bundleID),
              !path.hasPrefix("/System/Library/"), !path.hasPrefix("/usr/") else { return false }
        if regular { return true }
        let nested = path.dropLast(".app".count).contains(".app/")
        return !nested && !path.hasPrefix("/System/") && path.contains("/Applications/")
    }

    static func owner(of executable: String, among bundlePaths: [String]) -> String? {
        bundlePaths.filter { executable.hasPrefix($0 + "/") }.max { $0.count < $1.count }
    }
}

struct SystemMemory: MemoryService {
    private let closeTimeout: TimeInterval = 10

    func snapshot() -> MemorySnapshot {
        var apps = runningApps()
        let paths = apps.map(\.bundlePath)
        var totals: [String: Int64] = [:]
        for pid in allPIDs() {
            guard let path = executablePath(pid), let owner = MemoryRules.owner(of: path, among: paths) else { continue }
            totals[owner, default: 0] += footprint(pid)
        }
        for i in apps.indices { apps[i].bytes = totals[apps[i].bundlePath] ?? 0 }
        return MemorySnapshot(usage: usage(), apps: apps.sorted { $0.bytes > $1.bytes })
    }

    func close(_ pids: [pid_t]) -> CloseResult {
        for pid in pids { NSRunningApplication(processIdentifier: pid)?.terminate() }
        let deadline = Date().addingTimeInterval(closeTimeout)
        var remaining = Set(pids)
        while Date() < deadline {
            remaining = remaining.filter(isRunning)
            if remaining.isEmpty { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return CloseResult(closed: Set(pids).subtracting(remaining), remaining: remaining)
    }

    private func runningApps() -> [MemoryApp] {
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard let bundleID = app.bundleIdentifier, let path = app.bundleURL?.path,
                  app.activationPolicy != .prohibited, isRunning(app.processIdentifier),
                  MemoryRules.isCandidate(bundleID: bundleID, path: path,
                                          regular: app.activationPolicy == .regular,
                                          ownID: Bundle.main.bundleIdentifier),
                  seen.insert(path).inserted else { return nil }
            return MemoryApp(id: app.processIdentifier, name: app.localizedName ?? bundleID, bundleID: bundleID,
                             bundlePath: path, icon: app.icon, inMenuBar: app.activationPolicy == .accessory)
        }
    }

    private func allPIDs() -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.prefix(max(0, Int(count))).filter { $0 > 0 }
    }

    private func executablePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    private func footprint(_ pid: pid_t) -> Int64 {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return status == 0 ? Int64(info.ri_phys_footprint) : 0
    }

    private func isRunning(_ pid: pid_t) -> Bool { kill(pid, 0) == 0 }

    private func usage() -> MemoryUsage {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        let total = Int64(ProcessInfo.processInfo.physicalMemory)
        guard status == KERN_SUCCESS else { return MemoryUsage(used: 0, total: total) }
        let appPages = Int64(stats.internal_page_count) - Int64(stats.purgeable_count)
        let pages = appPages + Int64(stats.wire_count) + Int64(stats.compressor_page_count)
        return MemoryUsage(used: pages * Int64(vm_kernel_page_size), total: total,
                           pressure: .current)
    }
}
