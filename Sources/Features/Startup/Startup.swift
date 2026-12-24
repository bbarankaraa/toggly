import AppKit
import Foundation

struct StartupItem: Identifiable, Equatable {
    enum Kind { case loginItem, agent, daemon }

    let id: String
    let kind: Kind
    let name: String
    let detail: String
    let path: String
    var enabled: Bool
    var running = false

    var canToggle: Bool { kind != .daemon }
    var isUpdater: Bool {
        let text = "\(id) \(path)".lowercased()
        return ["update", "keystone", "autoupdate"].contains { text.contains($0) }
    }
}

struct SavedLoginItem: Codable, Equatable {
    let name: String
    let path: String
}

struct LoginItemsResult {
    var items: [StartupItem]
    var error: String?
}

protocol StartupService {
    func agents() -> [StartupItem]
    func loginItems() -> LoginItemsResult
    func setEnabled(_ item: StartupItem, _ on: Bool) -> String?
}

enum StartupParser {
    static func disabledLabels(_ output: String) -> Set<String> {
        Set(output.split(separator: "\n").compactMap { line in
            let parts = line.components(separatedBy: "=>")
            guard parts.count == 2,
                  ["disabled", "true"].contains(parts[1].trimmingCharacters(in: .whitespaces)) else { return nil }
            return parts[0].trimmingCharacters(in: CharacterSet(charactersIn: " \t\""))
        })
    }

    static func runningLabels(_ output: String) -> Set<String> {
        Set(output.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t")
            guard parts.count == 3, Int(parts[0]) != nil else { return nil }
            return String(parts[2])
        })
    }

    static func item(plist: [String: Any], kind: StartupItem.Kind, disabled: Set<String>,
                     running: Set<String>) -> StartupItem? {
        guard let label = plist["Label"] as? String, !label.hasPrefix("com.apple."),
              let program = plist["Program"] as? String ?? (plist["ProgramArguments"] as? [String])?.first
        else { return nil }
        return StartupItem(id: label, kind: kind, name: displayName(label: label, program: program), detail: label,
                           path: program, enabled: !disabled.contains(label), running: running.contains(label))
    }

    static func displayName(label: String, program: String) -> String {
        if let app = program.split(separator: "/").first(where: { $0.hasSuffix(".app") }) {
            return String(app.dropLast(4))
        }
        let parts = label.split(separator: ".").map(String.init)
        return parts.count > 2 ? parts.dropFirst(2).joined(separator: " ") : label
    }

    static func loginItems(_ output: String) -> [SavedLoginItem] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.components(separatedBy: "\t")
            return parts.count == 2 && parts[1].hasPrefix("/") ? SavedLoginItem(name: parts[0], path: parts[1]) : nil
        }
    }

    static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

struct SystemStartup: StartupService {
    var agentFolders = [FileManager.default.homeDirectoryForCurrentUser.path + "/Library/LaunchAgents",
                        "/Library/LaunchAgents"]
    var daemonFolder = "/Library/LaunchDaemons"
    var defaults = UserDefaults.standard

    private let launchctl = "/bin/launchctl"
    private let savedKey = "disabledLoginItems"
    private var domain: String { "gui/\(getuid())" }

    func agents() -> [StartupItem] {
        let disabled = StartupParser.disabledLabels(runShell(launchctl, ["print-disabled", domain]).1)
        let running = StartupParser.runningLabels(runShell(launchctl, ["list"]).1)
        let agents = agentFolders.flatMap(plists).compactMap {
            StartupParser.item(plist: $0.content, kind: .agent, disabled: disabled, running: running)
        }
        let daemons = plists(in: daemonFolder).compactMap {
            StartupParser.item(plist: $0.content, kind: .daemon, disabled: [], running: [])
        }
        var seen = Set<String>()
        return (agents + daemons).filter { seen.insert($0.id).inserted }
    }

    func loginItems() -> LoginItemsResult {
        let (result, error) = runAppleScript("""
        tell application "System Events"
            set output to ""
            repeat with entry in login items
                set output to output & (name of entry) & tab & (path of entry) & linefeed
            end repeat
            return output
        end tell
        """)
        let active = StartupParser.loginItems(result?.stringValue ?? "")
        let inactive = saved.filter { item in !active.contains { $0.path == item.path } }
        let items = active.map { startupItem($0, enabled: true) } + inactive.map { startupItem($0, enabled: false) }
        return LoginItemsResult(items: items, error: error)
    }

    func setEnabled(_ item: StartupItem, _ on: Bool) -> String? {
        switch item.kind {
        case .agent: return setAgent(item.id, on)
        case .loginItem: return setLoginItem(SavedLoginItem(name: item.name, path: item.path), on)
        case .daemon: return "Bu öğe yalnızca Sistem Ayarları'ndan yönetilebilir."
        }
    }

    private func setAgent(_ label: String, _ on: Bool) -> String? {
        let target = "\(domain)/\(label)"
        let (status, output) = runShell(launchctl, [on ? "enable" : "disable", target])
        guard status == 0 else { return output.isEmpty ? "launchctl hatası (\(status))" : output }
        if !on {
            runShell(launchctl, ["bootout", target])
        } else if let file = agentFolders.flatMap(plists).first(where: { $0.content["Label"] as? String == label }) {
            runShell(launchctl, ["bootstrap", domain, file.path])
        }
        return nil
    }

    private func setLoginItem(_ item: SavedLoginItem, _ on: Bool) -> String? {
        let path = StartupParser.quoted(item.path)
        if on {
            guard FileManager.default.fileExists(atPath: item.path) else { return "\(item.name) artık bu Mac'te yok." }
            let error = runSystemEvents("make login item at end with properties {path:\(path), hidden:false}")
            if error == nil { saved.removeAll { $0.path == item.path } }
            return error
        }
        let before = saved
        saved = before.filter { $0.path != item.path } + [item]
        let error = runSystemEvents("delete (every login item whose path is \(path))")
        if error != nil { saved = before }
        return error
    }

    private func runSystemEvents(_ command: String) -> String? {
        runAppleScript("tell application \"System Events\" to \(command)").1
    }

    private var saved: [SavedLoginItem] {
        get { defaults.data(forKey: savedKey).flatMap { try? JSONDecoder().decode([SavedLoginItem].self, from: $0) } ?? [] }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: savedKey) }
    }

    private func startupItem(_ item: SavedLoginItem, enabled: Bool) -> StartupItem {
        StartupItem(id: item.path, kind: .loginItem, name: item.name, detail: item.path, path: item.path, enabled: enabled)
    }

    private func plists(in folder: String) -> [(path: String, content: [String: Any])] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return names.filter { $0.hasSuffix(".plist") }.sorted().compactMap { name in
            let path = "\(folder)/\(name)"
            guard let data = FileManager.default.contents(atPath: path),
                  let content = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            else { return nil }
            return (path, content)
        }
    }
}
