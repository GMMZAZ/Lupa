import Foundation

struct ScanDelta {
    let previousCount:Int
    var oldPaths=[String]()
    var entries=[Entry]()
}

struct ScanReport {
    var delta:ScanDelta?
    var entries: [Entry] = []
    var failures = 0
    var firstError: String?
    mutating func record(_ message: String) {
        failures += 1
        if firstError == nil { firstError = message }
    }
}

enum Scanner {
    static func scan(_ root: URL, hidden: Bool, direct: Bool = false, excluded: [String] = [], progress: (ScanReport) -> Void = { _ in }) throws -> ScanReport {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey,
                                          .addedToDirectoryDateKey, .contentModificationDateKey, .fileSizeKey]
        var options: FileManager.DirectoryEnumerationOptions = hidden
            ? [.skipsPackageDescendants] : [.skipsHiddenFiles, .skipsPackageDescendants]
        if direct { options.insert(.skipsSubdirectoryDescendants) }
        var report = ScanReport()
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
            options: options, errorHandler: { url, error in
                report.record("\(url.path): \(error.localizedDescription)")
                return !Task.isCancelled
            }) else {
            report.record("No se pudo leer \(root.path).")
            return report
        }
        // Constantes por árbol: antes se calculaban una vez por archivo visitado.
        let excludedExact = Set(excluded)
        let excludedPrefixes = excluded.map { $0 + "/" }
        let hasExclusions = !excluded.isEmpty
        let skipNames: Set<String> = ["node_modules", ".git", ".build", "DerivedData"]
        let homeLibrary = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library").path
        // Publish snapshots at increasing intervals to bound array copies on big trees.
        var last = ProcessInfo.processInfo.systemUptime
        var interval = 0.18
        while let url = walker.nextObject() as? URL {
            try Task.checkCancellation()
            autoreleasepool {
                do {
                    let info = try url.resourceValues(forKeys: keys)
                    let folder = info.isDirectory == true && info.isPackage != true && info.isSymbolicLink != true
                    let path = url.path
                    if hasExclusions && (excludedExact.contains(path) || excludedPrefixes.contains(where: { path.hasPrefix($0) })) {
                        if folder {walker.skipDescendants()}
                        return
                    }
                    if folder && (skipNames.contains(url.lastPathComponent) || path == homeLibrary) {
                        walker.skipDescendants()
                    }
                    var entry = Entry(path: path, folder: folder,
                                                modified: info.contentModificationDate ?? .distantPast,
                                                bytes: info.isPackage == true || info.isSymbolicLink == true ? nil : info.fileSize)
                    entry.added = info.addedToDirectoryDate
                    report.entries.append(entry)
                } catch {
                    report.record("\(url.path): \(error.localizedDescription)")
                }
            }
            if report.entries.count % 128 == 0 {
                let now = ProcessInfo.processInfo.systemUptime
                if now - last >= interval {
                    progress(report)
                    interval = min(interval * 1.7, 4)
                    last = now
                }
            }
        }
        return report
    }
}

extension Scanner {
    // File events are coalesced. Re-read only their immediate parent directories.
    static func update(_ report:ScanReport, paths:Set<String>, root:URL, otherRoots:Set<String> = [], hidden:Bool, excluded:[String]) throws -> ScanReport {
        let parents=Set(paths.map{($0 as NSString).deletingLastPathComponent})
        var result=report
        result.delta=nil
        var delta=ScanDelta(previousCount:report.entries.count)
        var folders = [String: Int]()
        var visited = 0, retained = 0
        var safe=report.failures==0
        try result.entries.removeAll {entry in
            visited += 1
            if visited % 4096 == 0 {try Task.checkCancellation()}
            if paths.contains(entry.path) {
                if entry.kind == .folder {safe=false}
                delta.oldPaths.append(entry.path)
                return true
            }
            if entry.kind == .folder && parents.contains(entry.path) {folders[entry.path] = retained}
            retained+=1
            return false
        }
        for path in parents where path==root.path || otherRoots.contains(path) || folders[path] != nil {
            let parent=URL(fileURLWithPath:path,isDirectory:true)
            guard parent.resolvingSymlinksInPath().standardizedFileURL.path==parent.standardizedFileURL.path else {safe=false;continue}
            // FSEvents can report just the child. Refresh the parent stamp as
            // well so adding the first or removing the last item updates its icon.
            if let index = folders[path],
               let stamp = try? parent.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
                result.entries[index].modified = stamp
                delta.oldPaths.append(result.entries[index].path)
                delta.entries.append(result.entries[index])
            }
            let current=try scan(parent,hidden:hidden,direct:true,excluded:excluded)
            if let error=current.firstError {result.record(error)}
            for entry in current.entries where paths.contains(entry.path) {
                if entry.kind == .folder {safe=false}
                result.entries.append(entry)
                delta.entries.append(entry)
            }
        }
        if safe && result.failures==0 {
            delta.entries.sort { (folders[$0.path] ?? Int.max) < (folders[$1.path] ?? Int.max) }
            result.delta=delta
        }
        return result
    }
}
