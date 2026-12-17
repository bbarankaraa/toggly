import AppKit
import Foundation

struct JunkItem: Identifiable {
    let url: URL
    var size: Int64
    var selected = false
    var id: String { url.path }

    var displayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
    }
}

struct JunkCategory: Identifiable {
    let id: String
    let title: String
    let icon: String
    let info: String
    var items: [JunkItem]

    var size: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedSize: Int64 { items.filter(\.selected).reduce(0) { $0 + $1.size } }
    var allSelected: Bool { !items.isEmpty && items.allSatisfy(\.selected) }
}

enum JunkScanner {
    static let fm = FileManager.default
    static let home = fm.homeDirectoryForCurrentUser
    static let lib = home.appendingPathComponent("Library")
    static let tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath()

    static let tempMinAge: TimeInterval = 3 * 24 * 3600

    static let protectedNames: [String] = [
        "com.apple.bird", "CloudKit", "com.apple.cloudd", "com.apple.akd", "com.apple.AuthKit",
        "FamilyCircle", "com.apple.iCloud", "com.apple.security", "com.apple.keychain",
        "com.apple.Safari", "com.apple.containermanagerd", "com.apple.nsurlsessiond",
        "com.apple.amsengagementd", "com.apple.passd", "com.apple.findmy", "com.apple.icloud",
        "com.apple.homed", "com.apple.mail", "com.apple.Photos", "com.apple.photoanalysisd",
    ]

    static var roots: [String: URL] {
        [
            "caches": lib.appendingPathComponent("Caches"),
            "logs": lib.appendingPathComponent("Logs"),
            "crash": lib.appendingPathComponent("Logs/DiagnosticReports"),
            "temp": tempDir,
        ].merging(devRoots) { a, _ in a }
    }

    static var devRoots: [String: URL] {
        let x = lib.appendingPathComponent("Developer/Xcode")
        return [
            "derived": x.appendingPathComponent("DerivedData"),
            "iosSupport": x.appendingPathComponent("iOS DeviceSupport"),
            "watchSupport": x.appendingPathComponent("watchOS DeviceSupport"),
            "tvSupport": x.appendingPathComponent("tvOS DeviceSupport"),
            "visionSupport": x.appendingPathComponent("visionOS DeviceSupport"),
            "previews": x.appendingPathComponent("UserData/Previews"),
            "docCache": x.appendingPathComponent("DocumentationCache"),
            "simcache": lib.appendingPathComponent("Developer/CoreSimulator/Caches"),
            "npm": home.appendingPathComponent(".npm/_cacache"),
            "gradle": home.appendingPathComponent(".gradle/caches"),
            "cargo": home.appendingPathComponent(".cargo/registry/cache"),
            "bun": home.appendingPathComponent(".bun/install/cache"),
        ]
    }

    static var updateRoots: [URL] {
        [lib.appendingPathComponent("iTunes/iPhone Software Updates"),
         lib.appendingPathComponent("iTunes/iPad Software Updates")]
    }

    static let appCacheFolderNames: Set<String> = [
        "Cache", "CachedData", "Code Cache", "GPUCache", "DawnCache",
        "DawnGraphiteCache", "DawnWebGPUCache", "ShaderCache", "GrShaderCache",
    ]
    static var appSupport: URL { lib.appendingPathComponent("Application Support") }

    static func scan() -> [JunkCategory] {
        let running = runningIdentifiers()
        var appCaches: [JunkItem] = [], appleCaches: [JunkItem] = []

        for url in children(of: roots["caches"]!) {
            let name = url.lastPathComponent
            guard allowed(name), !isRunning(name, running) else { continue }
            guard name != Bundle.main.bundleIdentifier else { continue }
            let item = JunkItem(url: url, size: AppScanner.size(of: url) ?? 0)
            if name.hasPrefix("com.apple.") { appleCaches.append(item) } else { appCaches.append(item) }
        }

        let logs = children(of: roots["logs"]!)
            .filter { $0.lastPathComponent != "DiagnosticReports" && allowed($0.lastPathComponent)
                && !isRunning($0.lastPathComponent, running) }
            .map { JunkItem(url: $0, size: AppScanner.size(of: $0) ?? 0) }

        let crashes = children(of: roots["crash"]!)
            .filter { allowed($0.lastPathComponent) }
            .map { JunkItem(url: $0, size: AppScanner.size(of: $0) ?? 0) }

        let now = Date()
        let temps = children(of: roots["temp"]!).filter { url in
            guard allowed(url.lastPathComponent) else { return false }
            let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? now
            return now.timeIntervalSince(mod) > tempMinAge
        }.map { JunkItem(url: $0, size: AppScanner.size(of: $0) ?? 0) }

        var dev: [JunkItem] = []
        for root in devRoots.values {
            dev += children(of: root).map { JunkItem(url: $0, size: AppScanner.size(of: $0) ?? 0) }
        }

        var updates: [JunkItem] = []
        for root in updateRoots {
            updates += children(of: root).filter { $0.pathExtension.lowercased() == "ipsw" }
                .map { JunkItem(url: $0, size: AppScanner.size(of: $0) ?? 0) }
        }

        var inApp: [JunkItem] = []
        for appDir in children(of: appSupport) {
            let appName = appDir.lastPathComponent
            guard allowed(appName), !isRunning(appName, running) else { continue }
            for sub in children(of: appDir) where appCacheFolderNames.contains(sub.lastPathComponent) {
                inApp.append(JunkItem(url: sub, size: AppScanner.size(of: sub) ?? 0))
            }
        }

        func sorted(_ a: [JunkItem]) -> [JunkItem] { a.filter { $0.size > 0 }.sorted { $0.size > $1.size } }

        return [
            JunkCategory(id: "appCaches", title: "Uygulama önbellekleri", icon: "square.stack.3d.up.fill",
                         info: "Uygulamalar ihtiyaç duyunca yeniden oluşturur. Açık uygulamalarınki atlanır.",
                         items: sorted(appCaches)),
            JunkCategory(id: "inAppCaches", title: "Uygulama içi önbellekler", icon: "shippingbox.fill",
                         info: "Slack, Discord, VS Code gibi uygulamaların kendi klasörlerindeki önbellekler. Açık uygulamalarınki atlanır.",
                         items: sorted(inApp)),
            JunkCategory(id: "appleCaches", title: "Sistem önbellekleri", icon: "gearshape.2.fill",
                         info: "macOS servislerinin önbellekleri. Hesap, iCloud ve güvenlikle ilgili olanlar atlanır.",
                         items: sorted(appleCaches)),
            JunkCategory(id: "logs", title: "Günlük dosyaları", icon: "doc.text.fill",
                         info: "Uygulamaların tuttuğu kayıtlar; gerekirse yeniden oluşur. Açık uygulamalarınki atlanır.",
                         items: sorted(logs)),
            JunkCategory(id: "crash", title: "Çökme raporları", icon: "exclamationmark.triangle.fill",
                         info: "Eski çökme ve hata raporları.",
                         items: sorted(crashes)),
            JunkCategory(id: "temp", title: "Geçici dosyalar", icon: "clock.arrow.circlepath",
                         info: "3 günden eski geçici dosyalar. Yeni olanlara dokunulmaz.",
                         items: sorted(temps)),
            JunkCategory(id: "dev", title: "Geliştirici verileri", icon: "hammer.fill",
                         info: "Xcode derleme verileri, cihaz sembolleri ve paket önbellekleri; yeniden indirilebilir.",
                         items: sorted(dev)),
            JunkCategory(id: "updates", title: "iPhone/iPad güncelleme dosyaları", icon: "iphone.and.arrow.forward",
                         info: "Eski iOS yazılım güncellemeleri (.ipsw); gerekirse yeniden indirilir.",
                         items: sorted(updates)),
        ].filter { !$0.items.isEmpty }
    }

    static func allowed(_ name: String) -> Bool {
        let lower = name.lowercased()
        if lower.contains("google") { return false }
        if name.hasPrefix(".") { return false }
        for p in protectedNames {
            let pl = p.lowercased()
            if lower == pl || lower.hasPrefix(pl + ".") { return false }
            if pl.hasPrefix("com.apple.") && lower.hasPrefix(pl) { return false }
        }
        return true
    }

    static func verify(_ item: JunkItem) -> Bool {
        let parent = item.url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
        let name = item.url.lastPathComponent
        guard allowed(name), !name.isEmpty, name != "..", name != "." else { return false }
        let norm = { (u: URL) in u.resolvingSymlinksInPath().standardizedFileURL.path }
        if roots.values.contains(where: { norm($0) == parent }) { return true }
        if updateRoots.contains(where: { norm($0) == parent }) { return item.url.pathExtension.lowercased() == "ipsw" }
        let appDir = item.url.deletingLastPathComponent()
        return appCacheFolderNames.contains(name)
            && norm(appDir.deletingLastPathComponent()) == norm(appSupport)
            && allowed(appDir.lastPathComponent)
    }

    private static func children(of dir: URL) -> [URL] {
        (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey],
                                     options: [.skipsHiddenFiles])) ?? []
    }

    private static func runningIdentifiers() -> Set<String> {
        var s = Set<String>()
        for app in NSWorkspace.shared.runningApplications {
            if let id = app.bundleIdentifier { s.insert(id.lowercased()) }
            if let n = app.localizedName { s.insert(n.lowercased()) }
            if let exe = app.executableURL?.lastPathComponent { s.insert(exe.lowercased()) }
        }
        return s
    }

    private static func isRunning(_ name: String, _ running: Set<String>) -> Bool {
        let l = name.lowercased()
        return running.contains(l) || running.contains { l.hasPrefix($0 + ".") && $0.contains(".") }
    }

    static func clean(_ items: [JunkItem]) -> (freed: Int64, trashed: Set<String>, failed: Int) {
        var freed: Int64 = 0, trashed = Set<String>(), failed = 0
        for item in items where item.selected && verify(item) {
            do {
                try fm.trashItem(at: item.url, resultingItemURL: nil)
                freed += item.size
                trashed.insert(item.id)
            } catch {
                failed += 1
            }
        }
        return (freed, trashed, failed)
    }
}
