import AppKit

struct Disks: DiskControl {
    private let keys: [URLResourceKey] = [.volumeIsEjectableKey, .volumeIsRemovableKey,
                                          .volumeIsInternalKey, .volumeIsRootFileSystemKey, .volumeNameKey]

    func ejectAll() -> EjectResult {
        var result = EjectResult()
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                            options: [.skipHiddenVolumes]) ?? []
        for url in volumes where url.path.hasPrefix("/Volumes/") {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), isExternal(values) else { continue }
            let name = values.volumeName ?? url.lastPathComponent
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                result.ejected.append(name)
            } catch {
                result.failed.append(name)
            }
        }
        return result
    }

    private func isExternal(_ v: URLResourceValues) -> Bool {
        guard v.volumeIsRootFileSystem != true else { return false }
        return v.volumeIsEjectable == true || v.volumeIsRemovable == true || v.volumeIsInternal == false
    }
}
