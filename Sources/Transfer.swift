import AppKit

struct TransferResult {
    var completed = 0
    var skipped = 0
    var failures = 0
    var firstError: String?
    var records = [OperationRecord]()
    var createdFolder:String? = nil
    var createdInode:UInt64? = nil

    mutating func failed(_ path: String, _ error: Error) {
        failures += 1
        if firstError == nil { firstError = (path as NSString).lastPathComponent + " · " + error.localizedDescription }
    }
}

extension Files {
    // When search results contain a folder and its descendants, carry the
    // descendants inside that folder. Never flatten them into the destination.
    static func transfer(_ files: [URL], to folder: URL, move: Bool,
                         progress: (Int) -> Void = { _ in }) -> TransferResult {
        var result = TransferResult()
        let destination = folder.standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: destination.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            result.failed(folder.path, LupaError("La carpeta de destino ya no está disponible."))
            return result
        }
        let paths = Set(files.map { $0.standardizedFileURL.path })
        var seen = Set<String>()
        var parents = [String: URL]()
        var last = ProcessInfo.processInfo.systemUptime
        for (index, file) in files.enumerated() {
            if ProcessInfo.processInfo.systemUptime - last > 0.2 {
                progress(index)
                last = ProcessInfo.processInfo.systemUptime
            }
            autoreleasepool {
                let source = file.standardizedFileURL
                let path = source.path
                guard file.isFileURL, path != "/", seen.insert(path).inserted else { result.skipped += 1; return }
                let parent = source.deletingLastPathComponent()
                if parents[parent.path] == nil { parents[parent.path] = parent.resolvingSymlinksInPath() }
                let actual = parents[parent.path]!
                let canonical = actual.appendingPathComponent(source.lastPathComponent, isDirectory: source.hasDirectoryPath).path
                // Select All may include the destination itself.
                if canonical == destination.path || (move && actual.path == destination.path) {
                    result.skipped += 1
                    return
                }
                if destination.path.hasPrefix(canonical + "/") {
                    result.failed(path, LupaError("Una carpeta no puede contenerse a sí misma."))
                    return
                }
                var ancestor = parent.path
                while ancestor != "/" && !ancestor.isEmpty {
                    if paths.contains(ancestor) { result.skipped += 1; return }
                    ancestor = (ancestor as NSString).deletingLastPathComponent
                }
                let to = unique(destination.appendingPathComponent(source.lastPathComponent, isDirectory: source.hasDirectoryPath))
                do {
                    if move { result.records.append(try Files.move(source, to: to, label: "Mover")) }
                    else { try fm.copyItem(at: source, to: to) }
                    result.completed += 1
                } catch { result.failed(path, error) }
            }
        }
        return result
    }

    static func undoGroup(_ record: OperationRecord) -> TransferResult {
        var result = TransferResult()
        for item in (record.members ?? [record]).reversed() {
            do {
                try Files.undo(item)
                result.completed += 1
            } catch {
                result.records.append(item)
                result.failed(item.new, error)
            }
        }
        // rmdir only succeeds if the directory we created is still empty.
        if result.failures==0,let path=record.createdFolder,let number=record.createdInode,
           Files.numberMatches(URL(fileURLWithPath:path),number) { _ = rmdir(path) }
        result.records.reverse()
        return result
    }
}

extension OperationRecord {
    static func group(_ records: [OperationRecord]) -> OperationRecord? {
        guard let first = records.first else { return nil }
        guard records.count > 1 else { return first }
        let source = (first.old as NSString).deletingLastPathComponent
        let destination = (first.new as NSString).deletingLastPathComponent
        let singleSource = records.allSatisfy { ($0.old as NSString).deletingLastPathComponent == source }
        let singleDestination = records.allSatisfy { ($0.new as NSString).deletingLastPathComponent == destination }
        return OperationRecord(date: first.date, old: singleSource ? source : "Varias carpetas",
                               new: singleDestination ? destination : "Varias carpetas",
                               action: "Mover \(records.count) elementos", inode: nil, members: records)
    }
}

extension Model {
    func transfer(_ files: [URL], to folder: URL, move: Bool) {
        if let owner {owner.transfer(files,to:folder,move:move);return}
        guard !transferring, !files.isEmpty, folder.isFileURL else { return }
        transferring = true
        let verb = move ? "Moviendo" : "Copiando"
        notify("\(verb) \(files.count)…")
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Files.transfer(files, to: folder, move: move) { index in
                DispatchQueue.main.async { [weak self] in self?.notify("\(verb) \(index) de \(files.count)…") }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if let operation = OperationRecord.group(result.records) { self.record(operation) }
                let label = move ? "Movidos" : "Copiados"
                self.finishTransfer(result, moved:result.failures == 0 ? result.records : [], message: "\(label) · \(result.completed) a \(folder.lastPathComponent)")
            }
        }
    }

    func undo(_ operation: OperationRecord) {
        guard !transferring, operations.contains(where: { $0.id == operation.id }) else { return }
        transferring = true
        notify("Deshaciendo…")
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Files.undoGroup(operation)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let failed = Set(result.records.map(\.id))
                for member in operation.members ?? [operation] where !failed.contains(member.id) {
                    FolderMarks.shared.follow(member,defaults:self.defaults,reverse:true)
                }
                if let index = self.operations.firstIndex(where: { $0.id == operation.id }) {
                    if var remaining = OperationRecord.group(result.records) {
                        remaining.createdFolder=operation.createdFolder
                        remaining.createdInode=operation.createdInode
                        self.operations[index] = remaining
                    } else { self.operations.remove(at: index) }
                    self.saveHistory()
                }
                self.finishTransfer(result, message: "Movimientos deshechos · \(result.completed)")
            }
        }
    }

    func finishTransfer(_ result: TransferResult, moved:[OperationRecord]=[], message: String) {
        transferring = false
        refreshPanes(moved:moved)
        notify(result.skipped > 0 ? message + " · Omitidos: \(result.skipped)" : message)
        if let error = result.firstError {
            let alert = NSAlert()
            alert.messageText = "Completados: \(result.completed) · Fallos: \(result.failures)"
            alert.informativeText = error
            alert.runModal()
        }
    }
}
