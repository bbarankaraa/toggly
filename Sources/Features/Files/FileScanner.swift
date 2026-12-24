import CryptoKit
import Foundation

struct FileItem: Identifiable, Equatable {
    let url: URL
    let size: Int64
    let modified: Date
    let created: Date
    let lastUsed: Date?
    let inode: UInt64
    let inCloud: Bool

    var id: String { url.path }
    var isInstaller: Bool { ["dmg", "pkg", "mpkg", "xip", "iso"].contains(url.pathExtension.lowercased()) }
    var displayPath: String {
        (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }
}

struct DuplicateGroup: Identifiable, Equatable {
    var files: [FileItem]
    var id: String { files.first?.id ?? "" }
    var size: Int64 { files.first?.size ?? 0 }
}

struct TrashResult {
    var trashed: Set<String> = []
    var failed = 0
    var bytes: Int64 = 0
}

protocol FileService {
    func scan() -> [FileItem]
    func duplicates(in files: [FileItem]) -> [DuplicateGroup]
    func trash(_ files: [FileItem]) -> TrashResult
    func isUnchanged(_ file: FileItem) -> Bool
}

struct FileScanner: FileService {
    static let largeLimit: Int64 = 100_000_000
    static let duplicateLimit: Int64 = 1_000_000

    var roots: [URL] = ["Downloads", "Desktop", "Documents", "Movies", "Music", "Pictures"].map {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent($0)
    }

    private static let keys: Set<URLResourceKey> = [
        .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .fileAllocatedSizeKey,
        .contentModificationDateKey, .creationDateKey, .contentAccessDateKey, .isUbiquitousItemKey
    ]
    private static let skippedFolders: Set<String> = ["node_modules", "Pods", "DerivedData", "venv"]
    private let sampleSize = 65_536

    func scan() -> [FileItem] { roots.flatMap(files) }

    private func files(in root: URL) -> [FileItem] {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(Self.keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var result: [FileItem] = []
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: Self.keys) else { continue }
            if values.isDirectory == true {
                if isProject(url) { enumerator.skipDescendants() }
            } else if let item = item(url, values), item.size >= Self.duplicateLimit {
                result.append(item)
            }
        }
        return result
    }

    private func isProject(_ folder: URL) -> Bool {
        Self.skippedFolders.contains(folder.lastPathComponent)
            || FileManager.default.fileExists(atPath: folder.appendingPathComponent(".git").path)
    }

    private func item(_ url: URL, _ values: URLResourceValues) -> FileItem? {
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, (values.fileAllocatedSize ?? 0) > 0 else { return nil }
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return FileItem(url: url, size: Int64(size), modified: values.contentModificationDate ?? .distantPast,
                        created: values.creationDate ?? .distantPast, lastUsed: values.contentAccessDate,
                        inode: info.st_ino, inCloud: values.isUbiquitousItem == true)
    }

    func duplicates(in files: [FileItem]) -> [DuplicateGroup] {
        var inodes = Set<UInt64>()
        let unique = files.filter { inodes.insert($0.inode).inserted }
        return groups(unique) { "\($0.size)" }
            .flatMap { groups($0, key: sampleHash) }
            .flatMap { groups($0, key: fullHash) }
            .map { DuplicateGroup(files: $0.sorted { ($0.created, $0.id) < ($1.created, $1.id) }) }
            .sorted { $0.size * Int64($0.files.count - 1) > $1.size * Int64($1.files.count - 1) }
    }

    private func groups(_ files: [FileItem], key: (FileItem) -> String?) -> [[FileItem]] {
        var result: [String: [FileItem]] = [:]
        for file in files {
            if let value = key(file) { result[value, default: []].append(file) }
        }
        return result.values.filter { $0.count > 1 }
    }

    private func sampleHash(_ file: FileItem) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file.url) else { return nil }
        defer { try? handle.close() }
        guard var data = try? handle.read(upToCount: sampleSize) else { return nil }
        try? handle.seek(toOffset: UInt64(max(0, file.size - Int64(sampleSize))))
        if let tail = try? handle.read(upToCount: sampleSize) { data.append(tail) }
        return SHA256.hash(data: data).description
    }

    private func fullHash(_ file: FileItem) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file.url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        do {
            while try autoreleasepool(invoking: {
                guard let data = try handle.read(upToCount: 4_194_304), !data.isEmpty else { return false }
                hasher.update(data: data)
                return true
            }) {}
        } catch { return nil }
        return hasher.finalize().description
    }

    func isUnchanged(_ file: FileItem) -> Bool {
        let fresh = URL(fileURLWithPath: file.url.path)
        guard roots.contains(where: { fresh.path.hasPrefix($0.path + "/") }),
              let values = try? fresh.resourceValues(forKeys: Self.keys),
              let current = item(fresh, values) else { return false }
        return current.size == file.size && current.modified == file.modified && current.inode == file.inode
    }

    func trash(_ files: [FileItem]) -> TrashResult {
        files.reduce(into: TrashResult()) { result, file in
            guard isUnchanged(file),
                  (try? FileManager.default.trashItem(at: file.url, resultingItemURL: nil)) != nil else {
                result.failed += 1
                return
            }
            result.trashed.insert(file.id)
            result.bytes += file.size
        }
    }
}
