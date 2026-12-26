import AppKit

struct StudyFile: Equatable {
    let path: String
    let modified: Date
    let size: Int?
    let inode: UInt64

    init?(_ entry: Entry) {
        guard let inode = OperationRecord.number(entry.url) else { return nil }
        path = entry.path
        modified = entry.modified
        size = entry.bytes
        self.inode = inode
    }
}

struct StudyPlan: Identifiable {
    let entry: Entry
    let file: StudyFile
    let subject: Subject?
    var customName:String? = nil
    let suggestedName: String
    let suggestedFolder: URL?
    let createsFolder: Bool
    var editedName: String?
    var editedFolder: URL?
    var selected = true

    var id: String { entry.path }
    var folder: URL? { editedFolder ?? suggestedFolder }
    var name: String { editedName ?? suggestedName }
    var filename: String {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = (entry.name as NSString).pathExtension
        if ext.isEmpty || title.lowercased().hasSuffix("." + ext.lowercased()) { return title }
        return title + "." + ext
    }
    var ready: Bool {
        guard folder != nil, Files.valid(name), !filename.hasPrefix("."),
              filename.utf8.count <= 255, !filename.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return false }
        let stem = entry.ext.isEmpty ? filename : (filename as NSString).deletingPathExtension
        return Files.valid(stem)
    }
}

struct StudyInboxResult {
    var plans = [StudyPlan]()
    var uncertain = 0
    var folderWarning: String?

    struct Analysis {
        let file: StudyFile
        let ocr: Bool
        let classification: StudyClassification?
        var custom:CustomTopic? = nil
        let title: String?
    }
    var cache = [String: Analysis]()
}

enum StudyInbox {
    static func scan(downloads: URL, documents: URL, excluded: [String], ocr: Bool,
                     previous: [String: StudyInboxResult.Analysis], now: Date = Date(),
                     waitForWrite: TimeInterval = 30, refreshDestinations: Bool = true,topics:[CustomTopic]=[]) async throws -> StudyInboxResult? {
        var result = StudyInboxResult()
        let downloads = downloads.resolvingSymlinksInPath().standardizedFileURL
        let documents = documents.resolvingSymlinksInPath().standardizedFileURL
        if excluded.contains(where: { downloads.path == $0 || downloads.path.hasPrefix($0 + "/") }) { return result }
        let report = try Scanner.scan(downloads,hidden:false,direct:true,excluded:excluded)
        if let message = report.firstError { throw LupaError(message) }
        let entries = report.entries.filter { item in
            let arrival = item.added ?? item.modified
            return arrival > now.addingTimeInterval(-7 * 86400) &&
                max(arrival,item.modified) <= now.addingTimeInterval(-waitForWrite) &&
                (item.kind == .document || item.ext == "markdown") &&
                Extraction.supported(item,ocr:ocr)
        }.sorted { ($0.added ?? $0.modified) > ($1.added ?? $1.modified) }
        let files = entries.compactMap { entry in
            Files.eligible(entry) ? StudyFile(entry).map { (entry,$0) } : nil
        }
        if !refreshDestinations, files.count == previous.count,
           files.allSatisfy({ previous[$0.1.path]?.file == $0.1 && previous[$0.1.path]?.ocr == ocr }) {
            return nil
        }
        guard !files.isEmpty else { return result }

        var destinations = [Subject: [URL]]()
        var other=[String:[URL]]()
        let otherNames=Set((CustomTopic.presets+topics).map{normalized($0.name)})
        let ignored = excluded + [documents.appendingPathComponent("codex").path, LocalIndex.directory.path]
        let options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
        var folderError = false
        let folders = Files.fm.enumerator(at: documents, includingPropertiesForKeys: Array(keys), options: options,
                                          errorHandler: { _,_ in folderError = true; return !Task.isCancelled })
        while let url = folders?.nextObject() as? URL {
            try Task.checkCancellation()
            guard let values = try? url.resourceValues(forKeys: keys), values.isDirectory == true else { continue }
            if values.isPackage == true || values.isSymbolicLink == true ||
                ignored.contains(where: { url.path == $0 || url.path.hasPrefix($0 + "/") }) ||
                ["node_modules", "DerivedData"].contains(url.lastPathComponent) {
                folders?.skipDescendants()
                continue
            }
            let key=normalized(url.lastPathComponent)
            if otherNames.contains(key) {other[key,default:[]].append(url)}
            if let subject = Subject.allCases.first(where: { $0.names.contains(normalized(url.lastPathComponent)) }) {
                destinations[subject, default: []].append(url)
                folders?.skipDescendants()
            } else if (folders?.level ?? 0) >= 5 {
                folders?.skipDescendants()
            }
        }
        if folders == nil || folderError {
            result.folderWarning = "Algunas carpetas de Documentos no se pudieron consultar. Puedes elegir el destino."
        }

        for (entry,file) in files {
            try Task.checkCancellation()
            let analysis: StudyInboxResult.Analysis
            if let cached = previous[file.path], cached.file == file, cached.ocr == ocr {
                analysis = cached
            } else {
                let pages = autoreleasepool { Extraction.read(entry,ocr:ocr,pageLimit:10) }
                let text = String(pages.map { String($0.body.prefix(4000)) }.joined(separator:"\n").prefix(24000))
                let name = (entry.name as NSString).deletingPathExtension
                var classification: StudyClassification?
                let wordCount = terms(text).count
                let custom=CustomTopic.classify(text,name:name,custom:topics)
                if custom == nil,wordCount >= 5 {
                    classification = StudyClassification.classify(name:name,text:text)
                    if classification == nil, wordCount >= 35, #available(macOS 26.0, *) {
                        classification = await StudyClassification.localSuggestion(text:text)
                    }
                }
                let title=custom.map { topic in
                    StudyClassification.isGeneric(name) ? SmartTitle.title(text,topic:topic.name,item:entry):name
                } ?? classification?.title(for:name,text:text)
                analysis = .init(file:file,ocr:ocr,classification:classification,custom:custom,title:title)
            }
            result.cache[entry.path] = analysis
            if let topic=analysis.custom,let title=analysis.title {
                let paths=other[normalized(topic.name)] ?? []
                let configured=topic.directory.map {URL(fileURLWithPath:$0,isDirectory:true)}
                let proposed=documents.appendingPathComponent(topic.name,isDirectory:true)
                let create=configured==nil && paths.isEmpty && !folderError && folders != nil && BatchPlan.safe(topic.name)
                var target=configured ?? (paths.count==1 ? paths.first : (create ? proposed:nil))
                if let path=target?.path, ignored.contains(where:{path==$0 || path.hasPrefix($0+"/")}) || path==downloads.path {target=nil}
                result.plans.append(StudyPlan(entry:entry,file:file,subject:nil,customName:topic.name,suggestedName:title,suggestedFolder:target,createsFolder:create && target != nil))
                continue
            }
            guard let classification = analysis.classification, let title = analysis.title else {
                result.uncertain += 1
                continue
            }
            let candidates = destinations[classification.subject] ?? []
            let fallback = documents.appendingPathComponent(classification.subject.rawValue,isDirectory:true)
            let excludedFallback = ignored.contains { fallback.path == $0 || fallback.path.hasPrefix($0 + "/") }
            let create = candidates.isEmpty && !folderError && folders != nil && !excludedFallback
            let folder = candidates.count == 1 ? candidates.first : (create ? fallback : nil)
            result.plans.append(StudyPlan(entry:entry,file:file,subject:classification.subject,
                                          suggestedName:title,suggestedFolder:folder,createsFolder:create))
        }
        return result
    }

    static func move(_ plan: StudyPlan, from downloads: URL) throws -> OperationRecord {
        guard plan.ready, let folder = plan.folder,
              plan.entry.parent == downloads.resolvingSymlinksInPath().standardizedFileURL.path,
              Files.eligible(plan.entry), Files.numberMatches(plan.entry.url,plan.file.inode),
              let current = try? plan.entry.url.resourceValues(forKeys:[.contentModificationDateKey,.fileSizeKey]),
              current.contentModificationDate == plan.file.modified, current.fileSize == plan.file.size else {
            throw LupaError("El archivo ha cambiado o el destino no está listo. Actualiza la lista.")
        }
        let resolved = folder.standardizedFileURL.resolvingSymlinksInPath()
        guard resolved.path == folder.standardizedFileURL.path, resolved.path != plan.entry.parent else {
            throw LupaError("Elige una carpeta de destino válida.")
        }
        var isDirectory: ObjCBool = false
        if Files.fm.fileExists(atPath: resolved.path,isDirectory:&isDirectory) {
            guard isDirectory.boolValue else { throw LupaError("El destino no es una carpeta.") }
        } else {
            guard plan.editedFolder == nil, plan.createsFolder else { throw LupaError("La carpeta elegida ya no existe.") }
            try Files.fm.createDirectory(at:resolved,withIntermediateDirectories:false)
        }
        let target = Files.unique(resolved.appendingPathComponent(plan.filename))
        return try Files.move(plan.entry.url,to:target,label:"Clasificar por tema")
    }
}

extension Model {
    func openStudyInbox() {
        organizerTask?.cancel()
        organizing = false
        if root?.path != Place.shortcuts[0].url.path { navigate(Place.shortcuts[0].url) }
        section = .subjects
        refreshStudyInbox(force:true)
    }

    func refreshStudyInbox(force: Bool = false) {
        guard studyTask == nil, !transferring else { return }
        let refresh = force || !studyLoaded || studyMessage != nil
        let cache = studyCache, ocr = ocr, excluded = excluded,topics=topics
        studyTask = Task(priority:.utility) { @MainActor [weak self] in
            defer { self?.studyTask = nil }
            do {
                let result = try await StudyInbox.scan(downloads:Place.shortcuts[0].url,documents:Place.shortcuts[1].url,
                                                        excluded:excluded,ocr:ocr,previous:cache,refreshDestinations:refresh,topics:topics)
                guard !Task.isCancelled,let result, let self,self.topics==topics, !self.transferring else { return }
                let current = Dictionary(uniqueKeysWithValues: self.studyPlans.map { ($0.id,$0) })
                self.studyCache = result.cache
                if !self.studyLoaded { self.studyLoaded = true }
                let plans = result.plans.map { suggestion -> StudyPlan in
                    guard let prior = current[suggestion.id], prior.file == suggestion.file else { return suggestion }
                    var plan = suggestion
                    plan.selected = prior.selected
                    plan.editedName = prior.editedName
                    plan.editedFolder = prior.editedFolder
                    return plan
                }
                if plans != self.studyPlans { self.studyPlans = plans }
                if result.uncertain != self.studyUncertain { self.studyUncertain = result.uncertain }
                if result.folderWarning != self.studyMessage { self.studyMessage = result.folderWarning }
            } catch is CancellationError {} catch {
                if self?.studyMessage != error.localizedDescription { self?.studyMessage = error.localizedDescription }
            }
        }
    }

    func applyStudyPlans() {
        guard !transferring, !organizing else { return }
        let selected = studyPlans.filter { $0.selected && $0.ready }
        guard !selected.isEmpty else { return }
        transferring = true
        Task.detached(priority:.userInitiated) { [weak self] in
            var result = TransferResult()
            for plan in selected {
                do {
                    result.records.append(try StudyInbox.move(plan,from:Place.shortcuts[0].url))
                    result.completed += 1
                } catch { result.failed(plan.entry.path,error) }
            }
            DispatchQueue.main.async { [weak self, result] in
                guard let self else { return }
                if var record = OperationRecord.group(result.records) {
                    if result.completed > 1 {
                        record.action = "Clasificar \(result.completed) documentos"
                    }
                    self.record(record)
                }
                let moved = Set(result.records.map(\.old))
                self.studyPlans.removeAll { moved.contains($0.id) }
                self.transferring = false
                self.refreshPanes()
                self.refreshStudyInbox()
                self.notify(result.completed == 1 ? "Documento clasificado" : "\(result.completed) documentos clasificados")
                if let error = result.firstError {
                    let alert = NSAlert()
                    alert.messageText = "\(result.failures) documentos pendientes"
                    alert.informativeText = error
                    alert.runModal()
                }
            }
        }
    }
}

extension StudyPlan: Equatable {
    static func == (a: StudyPlan, b: StudyPlan) -> Bool {
        a.file == b.file && a.subject == b.subject && a.customName == b.customName && a.suggestedFolder == b.suggestedFolder &&
        a.suggestedName == b.suggestedName && a.createsFolder == b.createsFolder && a.editedName == b.editedName &&
        a.editedFolder == b.editedFolder && a.selected == b.selected
    }
}
