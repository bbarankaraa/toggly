import AppKit
import Foundation
import Security

final class InstalledApp: Identifiable, Hashable {
    let url: URL
    let name: String
    let bundleID: String?
    let version: String?
    let executable: String?
    lazy var icon: NSImage = NSWorkspace.shared.icon(forFile: url.path)
    lazy var teamID: String? = AppScanner.teamID(of: url)

    var id: String { url.path }

    init?(url: URL) {
        guard let bundle = Bundle(url: url) else { return nil }
        self.url = url
        name = url.deletingPathExtension().lastPathComponent
        bundleID = bundle.bundleIdentifier
        version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String
        executable = bundle.infoDictionary?["CFBundleExecutable"] as? String
    }

    static func == (a: InstalledApp, b: InstalledApp) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

enum LeftoverKind: String {
    case app, preferences, cache, appSupport, container, groupContainer, sharedGroup
    case savedState, webData, logs, crashReport, launchAgent, helperTool, receipt

    var title: String {
        switch self {
        case .app: return "Uygulama"
        case .preferences: return "Ayarlar"
        case .cache: return "Önbellek"
        case .appSupport: return "Uygulama verisi"
        case .container: return "Sandbox kapsayıcısı"
        case .groupContainer: return "Grup verisi"
        case .sharedGroup: return "Geliştiricinin grup verisi"
        case .savedState: return "Pencere durumu"
        case .webData: return "Web verisi / çerezler"
        case .logs: return "Günlükler"
        case .crashReport: return "Çökme raporu"
        case .launchAgent: return "Arka plan servisi"
        case .helperTool: return "Yardımcı araç"
        case .receipt: return "Kurulum kaydı"
        }
    }
}

struct Leftover: Identifiable {
    let url: URL
    let kind: LeftoverKind
    var selected = true
    var size: Int64?
    var receiptID: String?

    var id: String { receiptID.map { "receipt:" + $0 } ?? url.path }

    var displayPath: String {
        if let receiptID { return "pkgutil: \(receiptID)" }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
    }

    var isSystemDomain: Bool { receiptID != nil || !url.path.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.path) && kind != .app }
}

enum AppScanner {
    static let fm = FileManager.default
    static let home = fm.homeDirectoryForCurrentUser
    static let userLib = home.appendingPathComponent("Library")
    static let sysLib = URL(fileURLWithPath: "/Library")

    static let userRoots = ["Application Support", "Caches", "Containers", "Group Containers",
                            "Application Scripts", "HTTPStorages", "WebKit", "Cookies", "Preferences",
                            "Preferences/ByHost", "Saved Application State", "Logs",
                            "Logs/DiagnosticReports", "LaunchAgents"]
    static let systemRoots = ["Application Support", "Caches", "Preferences", "LaunchAgents",
                              "LaunchDaemons", "PrivilegedHelperTools", "Logs"]
    static let vendorRoots = ["Application Support", "Caches"]

    static var allowedParents: Set<String> {
        Set(userRoots.map { userLib.appendingPathComponent($0).path } +
            systemRoots.map { sysLib.appendingPathComponent($0).path })
    }
    static var vendorParents: Set<String> {
        Set(vendorRoots.map { userLib.appendingPathComponent($0).path } +
            vendorRoots.map { sysLib.appendingPathComponent($0).path })
    }
    static let appFolders = ["/Applications", fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]

    static func removableApps() -> [InstalledApp] {
        allApps(includeSystem: false).filter { app in
            guard let bid = app.bundleID else { return true }
            return !bid.hasPrefix("com.apple.") && bid != Bundle.main.bundleIdentifier
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func allApps(includeSystem: Bool) -> [InstalledApp] {
        var folders = appFolders
        if includeSystem { folders += ["/System/Applications", "/System/Applications/Utilities"] }
        var result: [InstalledApp] = []
        var seen = Set<String>()
        for folder in folders {
            let base = URL(fileURLWithPath: folder)
            guard let items = try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) else { continue }
            for item in items {
                if item.pathExtension == "app" {
                    if let a = InstalledApp(url: item), seen.insert(a.id).inserted { result.append(a) }
                } else if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                          let sub = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil) {
                    for s in sub where s.pathExtension == "app" {
                        if let a = InstalledApp(url: s), seen.insert(a.id).inserted { result.append(a) }
                    }
                }
            }
        }
        return result
    }

    static func teamID(of url: URL) -> String? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
        else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }

    static func embeddedIDs(of app: InstalledApp, bundleID bid: String) -> Set<String> {
        var ids = Set<String>()
        let contents = app.url.appendingPathComponent("Contents")
        guard let e = fm.enumerator(at: contents, includingPropertiesForKeys: nil,
                                    options: [.skipsHiddenFiles]) else { return ids }
        for case let u as URL in e {
            let ext = u.pathExtension
            guard ["app", "xpc", "appex"].contains(ext) else { continue }
            if let id = Bundle(url: u)?.bundleIdentifier,
               id.hasPrefix(bid + ".") || id.hasPrefix(bid + "-") {
                ids.insert(id)
            }
        }
        return ids
    }

    static func scan(_ app: InstalledApp) -> [Leftover] {
        var found: [String: Leftover] = [:]
        let bid = app.bundleID
        let isGoogleApp = bid?.lowercased().hasPrefix("com.google.") ?? false

        let others = allApps(includeSystem: true).filter { $0 != app }
        let otherIDs = Set(others.compactMap { $0.bundleID })
        let otherNames = Set(others.map { $0.name.lowercased() })

        var owned = Set<String>()
        if let bid {
            owned.insert(bid)
            owned.formUnion(embeddedIDs(of: app, bundleID: bid))
        }

        var names = Set<String>()
        for n in [app.name, app.executable].compactMap({ $0 }) where n.count >= 3 {
            let l = n.lowercased()
            if otherNames.contains(l) { continue }
            if otherNames.contains(where: { $0.hasPrefix(l + " ") }) { continue }
            names.insert(n)
        }

        func add(_ url: URL, _ kind: LeftoverKind, matchedID: String? = nil) {
            guard exists(url), isSafe(url, vendor: false) || isSafeVendor(url) else { return }
            let name = url.lastPathComponent
            let lower = name.lowercased()
            if lower.hasPrefix("com.apple.") || lower.hasPrefix("group.com.apple.") { return }
            if !isGoogleApp && url.path.lowercased().contains("google") { return }
            for o in otherIDs where name.contains(o) {
                if let m = matchedID, m.hasPrefix(o) { continue }
                return
            }
            found[url.path] = found[url.path] ?? Leftover(url: url, kind: kind)
        }

        found[app.url.path] = Leftover(url: app.url, kind: .app)

        let team = app.teamID
        for id in owned {
            let u = userLib
            add(u.appendingPathComponent("Application Support/\(id)"), .appSupport, matchedID: id)
            add(u.appendingPathComponent("Caches/\(id)"), .cache, matchedID: id)
            add(u.appendingPathComponent("Caches/\(id).ShipIt"), .cache, matchedID: id)
            add(u.appendingPathComponent("Containers/\(id)"), .container, matchedID: id)
            add(u.appendingPathComponent("Application Scripts/\(id)"), .container, matchedID: id)
            add(u.appendingPathComponent("Group Containers/\(id)"), .groupContainer, matchedID: id)
            add(u.appendingPathComponent("Group Containers/group.\(id)"), .groupContainer, matchedID: id)
            if let team { add(u.appendingPathComponent("Group Containers/\(team).\(id)"), .groupContainer, matchedID: id) }
            add(u.appendingPathComponent("HTTPStorages/\(id)"), .webData, matchedID: id)
            add(u.appendingPathComponent("HTTPStorages/\(id).binarycookies"), .webData, matchedID: id)
            add(u.appendingPathComponent("WebKit/\(id)"), .webData, matchedID: id)
            add(u.appendingPathComponent("Cookies/\(id).binarycookies"), .webData, matchedID: id)
            add(u.appendingPathComponent("Preferences/\(id).plist"), .preferences, matchedID: id)
            add(u.appendingPathComponent("Saved Application State/\(id).savedState"), .savedState, matchedID: id)
            add(u.appendingPathComponent("Logs/\(id)"), .logs, matchedID: id)

            let byHost = u.appendingPathComponent("Preferences/ByHost")
            for f in list(byHost) where f.hasPrefix(id + ".") && f.hasSuffix(".plist") {
                let middle = f.dropFirst(id.count + 1).dropLast(6)
                if !middle.isEmpty, middle.allSatisfy({ $0.isHexDigit || $0 == "-" }) {
                    add(byHost.appendingPathComponent(f), .preferences, matchedID: id)
                }
            }

            func oneComponentAfter(_ prefix: String, _ name: String) -> Bool {
                guard name.hasPrefix(prefix) else { return false }
                let rest = name.dropFirst(prefix.count)
                return !rest.isEmpty && !rest.contains(".")
            }
            let prefixRoots: [(String, LeftoverKind)] = [("Caches", .cache), ("HTTPStorages", .webData),
                                                         ("Containers", .container), ("Application Scripts", .container),
                                                         ("Group Containers", .groupContainer)]
            for (root, kind) in prefixRoots {
                let dir = u.appendingPathComponent(root)
                for f in list(dir) {
                    let candidates = [id + ".", "group." + id + "."] + (team.map { [$0 + "." + id + "."] } ?? [])
                    if candidates.contains(where: { oneComponentAfter($0, f) }) || f == "group." + id {
                        add(dir.appendingPathComponent(f), kind, matchedID: id)
                    }
                }
            }

            for root in vendorRoots {
                let dir = u.appendingPathComponent(root)
                for vendor in list(dir) where !vendor.hasPrefix(".") {
                    add(dir.appendingPathComponent(vendor).appendingPathComponent(id), .appSupport, matchedID: id)
                }
            }

            let s = sysLib
            add(s.appendingPathComponent("Application Support/\(id)"), .appSupport, matchedID: id)
            add(s.appendingPathComponent("Caches/\(id)"), .cache, matchedID: id)
            add(s.appendingPathComponent("Preferences/\(id).plist"), .preferences, matchedID: id)
            add(s.appendingPathComponent("PrivilegedHelperTools/\(id)"), .helperTool, matchedID: id)
            add(s.appendingPathComponent("Logs/\(id)"), .logs, matchedID: id)
        }

        for n in names {
            add(userLib.appendingPathComponent("Application Support/\(n)"), .appSupport)
            add(userLib.appendingPathComponent("Caches/\(n)"), .cache)
            add(userLib.appendingPathComponent("Logs/\(n)"), .logs)
            add(sysLib.appendingPathComponent("Application Support/\(n)"), .appSupport)
            let parts = n.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2 {
                for root in vendorRoots {
                    add(userLib.appendingPathComponent("\(root)/\(parts[0])/\(parts[1])"), .appSupport)
                }
            }
            let diag = userLib.appendingPathComponent("Logs/DiagnosticReports")
            for f in list(diag) where f.hasPrefix(n + "-") || f.hasPrefix(n + "_")
                || f.hasPrefix("ExcUserFault_" + n + "-") {
                add(diag.appendingPathComponent(f), .crashReport)
            }
        }

        if let team, !team.isEmpty, !others.contains(where: { $0.teamID == team }) {
            let gc = userLib.appendingPathComponent("Group Containers")
            for f in list(gc) where f.hasPrefix(team + ".") {
                add(gc.appendingPathComponent(f), .sharedGroup)
            }
        }

        let ownedDirs = [app.url.path] + found.values.map { $0.url.path }
        let launchDirs = [userLib.appendingPathComponent("LaunchAgents"),
                          sysLib.appendingPathComponent("LaunchAgents"),
                          sysLib.appendingPathComponent("LaunchDaemons")]
        for dir in launchDirs {
            for f in list(dir) where f.hasSuffix(".plist") {
                let url = dir.appendingPathComponent(f)
                guard let dict = NSDictionary(contentsOf: url) as? [String: Any] else { continue }
                let label = dict["Label"] as? String ?? ""
                let program = (dict["Program"] as? String) ?? (dict["ProgramArguments"] as? [String])?.first ?? ""
                let byLabel = owned.contains(label) || (bid.map { label.hasPrefix($0 + ".") } ?? false)
                let byProgram = !program.isEmpty && ownedDirs.contains { program.hasPrefix($0 + "/") }
                if byLabel || byProgram {
                    add(url, .launchAgent, matchedID: label)
                    add(sysLib.appendingPathComponent("PrivilegedHelperTools/\(label)"), .helperTool, matchedID: label)
                }
            }
        }

        var result = Array(found.values)

        if let bid {
            let (_, out) = runShell("/usr/sbin/pkgutil", ["--pkgs"])
            for pkg in out.split(separator: "\n").map(String.init)
            where owned.contains(pkg) || pkg.hasPrefix(bid + ".") {
                if !isGoogleApp && pkg.lowercased().contains("google") { continue }
                result.append(Leftover(url: URL(fileURLWithPath: "/var/db/receipts/\(pkg).plist"),
                                       kind: .receipt, receiptID: pkg))
            }
        }

        return result.sorted { a, b in
            if a.kind == .app { return true }
            if b.kind == .app { return false }
            return a.displayPath.localizedCaseInsensitiveCompare(b.displayPath) == .orderedAscending
        }
    }

    static func exists(_ url: URL) -> Bool {
        (try? fm.attributesOfItem(atPath: url.path)) != nil
    }

    private static func list(_ dir: URL) -> [String] {
        (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
    }

    static func isSafe(_ url: URL, vendor: Bool) -> Bool {
        let name = url.lastPathComponent
        guard !name.isEmpty, name != ".", name != "..", !url.path.contains("/../") else { return false }
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path
        return allowedParents.contains(parent) || allowedParents.contains(url.deletingLastPathComponent().path)
    }

    static func isSafeVendor(_ url: URL) -> Bool {
        let vendorDir = url.deletingLastPathComponent()
        let root = vendorDir.deletingLastPathComponent().path
        return vendorParents.contains(root) && !url.lastPathComponent.isEmpty
    }

    static func isSafeAppBundle(_ url: URL) -> Bool {
        guard url.pathExtension == "app", !url.path.hasPrefix("/System/") else { return false }
        let parent = url.deletingLastPathComponent().path
        let grand = url.deletingLastPathComponent().deletingLastPathComponent().path
        return appFolders.contains(parent) || appFolders.contains(grand)
    }

    static func verify(_ item: Leftover) -> Bool {
        if item.kind == .receipt { return item.receiptID != nil }
        if item.kind == .app { return isSafeAppBundle(item.url) }
        return isSafe(item.url, vendor: false) || isSafeVendor(item.url)
    }

    static func size(of url: URL) -> Int64? {
        if url.path.contains("/Library/Containers/") || url.path.contains("/Library/Group Containers/") { return nil }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return nil }
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        if !isDir.boolValue {
            let v = try? url.resourceValues(forKeys: keys)
            return Int64(v?.totalFileAllocatedSize ?? v?.fileAllocatedSize ?? 0)
        }
        var total: Int64 = 0
        if let e = fm.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }) {
            for case let f as URL in e {
                let v = try? f.resourceValues(forKeys: keys)
                total += Int64(v?.totalFileAllocatedSize ?? v?.fileAllocatedSize ?? 0)
            }
        }
        return total
    }
}

enum AppRemover {
    struct Result { var trashed: [Leftover] = []; var failed: [Leftover] = [] }

    static func remove(_ items: [Leftover]) -> Result {
        var result = Result()
        let items = items.filter { $0.selected && AppScanner.verify($0) }
        let uid = getuid()

        for i in items where i.kind == .launchAgent && i.url.path.hasPrefix(AppScanner.userLib.path) {
            runShell("/bin/launchctl", ["bootout", "gui/\(uid)", i.url.path])
        }

        var needAdmin: [Leftover] = []
        for i in items {
            if i.kind == .receipt { needAdmin.append(i); continue }
            do {
                try FileManager.default.trashItem(at: i.url, resultingItemURL: nil)
                result.trashed.append(i)
            } catch {
                let path = i.url.path.replacingOccurrences(of: "\"", with: "\\\"")
                let (_, err) = runAppleScript("tell application \"Finder\" to delete (POSIX file \"\(path)\" as alias)")
                if err == nil && !AppScanner.exists(i.url) { result.trashed.append(i) } else { needAdmin.append(i) }
            }
        }

        guard !needAdmin.isEmpty else { return result }

        let trash = AppScanner.home.appendingPathComponent(".Trash").path
        let stamp = Int(Date().timeIntervalSince1970)
        var cmds: [String] = []
        for i in needAdmin {
            if let pkg = i.receiptID {
                cmds.append("/usr/sbin/pkgutil --forget \(q(pkg)) >/dev/null 2>&1")
                continue
            }
            if i.kind == .launchAgent && i.url.path.hasPrefix("/Library/LaunchDaemons/") {
                cmds.append("/bin/launchctl bootout system \(q(i.url.path)) >/dev/null 2>&1")
            }
            let dest = "\(trash)/\(i.url.lastPathComponent) \(stamp)"
            cmds.append("/bin/mv \(q(i.url.path)) \(q(dest))")
        }
        let script = cmds.joined(separator: "; ")
        let escaped = script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        _ = runAppleScript("do shell script \"\(escaped)\" with administrator privileges")

        for i in needAdmin {
            let gone: Bool
            if let pkg = i.receiptID {
                gone = !runShell("/usr/sbin/pkgutil", ["--pkgs"]).1.split(separator: "\n").contains { $0 == pkg }
            } else {
                gone = !AppScanner.exists(i.url)
            }
            if gone { result.trashed.append(i) } else { result.failed.append(i) }
        }
        return result
    }

    private static func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
