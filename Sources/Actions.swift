import AppKit
import PDFKit
import CryptoKit

enum SectionMode: String {
    case files = "Archivos", review = "Organizar", duplicates = "Duplicados", heavy = "Archivos pesados", history = "Historial", subjects = "Clasificar por tema"
}
enum Rule: String, CaseIterable {
    case documents = "Documentos", pictures = "Imágenes", media = "Vídeos y audio", archives = "Comprimidos"
    static func forItem(_ e: Entry) -> Rule? {
        switch e.kind {
        case .image: return .pictures
        case .document:return .documents
        case .video,.audio:return .media
        case .archive:return .archives
        default:return nil
        }
    }
}

struct Proposal: Identifiable {
    let entry:Entry
    let rule:Rule?
    let keeper:Entry?
    var id:String {entry.path}
    var target:URL? {rule.map{entry.url.deletingLastPathComponent().appendingPathComponent($0.rawValue,isDirectory:true)}}
}

struct OperationRecord: Codable, Identifiable {
    var id = UUID()
    let date:Date
    let old:String
    let new:String
    var action:String
    let inode:UInt64?
    var members: [OperationRecord]? = nil
    var createdFolder:String? = nil
    var createdInode:UInt64? = nil
    static func number(_ url:URL) -> UInt64? {
        (try? FileManager.default.attributesOfItem(atPath:url.path)[.systemFileNumber] as? NSNumber)?.uint64Value
    }
}

enum Files {
    static let fm = FileManager.default
    static func valid(_ name:String) -> Bool {
        !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && ![".",".."].contains(name) && !name.contains("/") && !name.contains(":") && !name.contains("\0")
    }
    static func unique(_ path:URL) -> URL {
        var url=path, n=2
        while fm.fileExists(atPath:url.path) {
            let ext=path.pathExtension
            let name=path.deletingPathExtension().lastPathComponent + " \(n)" + (ext.isEmpty ? "" : "."+ext)
            url=path.deletingLastPathComponent().appendingPathComponent(name)
            n+=1
        }
        return url
    }
    static func move(_ source:URL, to target:URL?, label:String) throws -> OperationRecord {
        var result:NSURL?
        if let target {
            try fm.moveItem(at:source,to:target)
            result=target as NSURL
        } else {
            try fm.trashItem(at:source,resultingItemURL:&result)
        }
        guard let final=result as URL? else {throw LupaError("El archivo está en la Papelera. Puedes recuperarlo desde Finder.")}
        return OperationRecord(date:Date(),old:source.path,new:final.path,action:label,inode:OperationRecord.number(final))
    }
    static func undo(_ record:OperationRecord) throws {
        let start=URL(fileURLWithPath:record.new), end=URL(fileURLWithPath:record.old)
        guard let inode=record.inode, numberMatches(start,inode), !fm.fileExists(atPath:end.path) else {
            throw LupaError("La ruta original está ocupada o no se reconoce el archivo actual.")
        }
        try fm.moveItem(at:start,to:end)
    }
    static func numberMatches(_ url:URL,_ n:UInt64) -> Bool {OperationRecord.number(url)==n}
    static func convert(_ url:URL,to format:String) throws -> URL {
        guard let image=NSImage(contentsOf:url), let tiff=image.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff) else {throw LupaError("No se pudo leer "+url.lastPathComponent)}
        let data:Data?
        if format=="pdf" {
            let doc=PDFDocument()
            guard let page=PDFPage(image:image) else {throw LupaError("No se pudo crear el PDF.")}
            doc.insert(page,at:0)
            data=doc.dataRepresentation()
        } else {
            data=rep.representation(using:format=="png" ? .png:.jpeg,properties:[.compressionFactor:0.86,.fallbackBackgroundColor:NSColor.white])
        }
        guard let data else {throw LupaError("Error al convertir la imagen.")}
        let dest=unique(url.deletingPathExtension().appendingPathExtension(format))
        try data.write(to:dest,options:.withoutOverwriting)
        return dest
    }
    static func eligible(_ entry:Entry) -> Bool {
        guard entry.kind != .folder, (entry.bytes ?? 0)>0, !entry.name.hasPrefix("."),
              !["download","part","crdownload","tmp","partial"].contains(entry.ext),
              let values=try? entry.url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.ubiquitousItemDownloadingStatusKey]),
              values.isRegularFile==true,values.isSymbolicLink != true,values.ubiquitousItemDownloadingStatus != .notDownloaded else {return false}
        return true
    }
    static func duplicates(_ files:[Entry]) throws -> [Proposal] {
        let groups=Dictionary(grouping:files.filter{($0.bytes ?? 0)>0},by:{$0.bytes!})
        var result=[Proposal]()
        for group in groups.values where group.count>1 {
            var known=[SHA256.Digest:Entry]()
            for e in group.sorted(by:{$0.modified < $1.modified}) {
                try Task.checkCancellation()
                guard eligible(e),let handle=try? FileHandle(forReadingFrom:e.url) else {continue}
                defer {try? handle.close()}
                var hasher=SHA256()
                while let data=try handle.read(upToCount:1024*1024),!data.isEmpty {
                    try Task.checkCancellation()
                    hasher.update(data:data)
                }
                let digest=hasher.finalize()
                if let keeper=known[digest] {
                    result.append(Proposal(entry:e,rule:nil,keeper:keeper))
                } else {known[digest]=e}
            }
        }
        return result.sorted{($0.entry.bytes ?? 0)>($1.entry.bytes ?? 0)}
    }
    static func plans(_ entries:[Entry],rules:Set<Rule>,after:Date?=nil) -> [Proposal] {
        entries.compactMap { e in
            guard let rule=Rule.forItem(e),rules.contains(rule),eligible(e),e.modified.timeIntervalSinceNow < -60 else {return nil}
            if let after {
                guard let added=e.added,added>after,added.timeIntervalSinceNow < -86400,e.modified.timeIntervalSinceNow < -86400 else {return nil}
            }
            return Proposal(entry:e,rule:rule,keeper:nil)
        }
    }
    static func apply(_ p:Proposal) throws -> OperationRecord {
        guard eligible(p.entry),
              let info=try? p.entry.url.resourceValues(forKeys:[.contentModificationDateKey,.fileSizeKey]),
              info.contentModificationDate==p.entry.modified,info.fileSize==p.entry.bytes else {throw LupaError("El archivo ha cambiado. Vuelve a analizar la carpeta.")}
        if let keeper=p.keeper {
            guard eligible(keeper),fm.contentsEqual(atPath:keeper.path,andPath:p.entry.path),keeper.path != p.entry.path else {throw LupaError("Los archivos ya no coinciden.")}
            return try move(p.entry.url,to:nil,label:"Duplicado")
        }
        guard let folder=p.target, folder.resolvingSymlinksInPath().standardizedFileURL.path==folder.standardizedFileURL.path else {throw LupaError("Carpeta de destino no válida")}
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        return try move(p.entry.url,to:unique(folder.appendingPathComponent(p.entry.name)),label:"Organizar")
    }
}

extension Model {
    var selection:[Entry] { showGrid ? grid?.chosen ?? [] : table?.chosen ?? [] }
    func selectAllResults() { selectResults(IndexSet(integersIn: matches.indices)) }

    func selectResults(_ indexes: IndexSet) {
        guard !searching, let last = indexes.last, last < matches.count else { return }
        if showGrid, let grid, grid.revision == revision {
            grid.window?.makeFirstResponder(grid)
            grid.select(indexes)
        } else if !showGrid, let table, table.revision == revision {
            table.window?.makeFirstResponder(table)
            table.selectRowIndexes(indexes, byExtendingSelection: false)
        }
    }
    func record(_ op:OperationRecord) {
        if let owner {owner.record(op);return}
        FolderMarks.shared.follow(op,defaults:defaults)
        operations.insert(op,at:0)
        operations=Array(operations.prefix(200))
        saveHistory()
    }
    func saveHistory() {defaults?.set(try? JSONEncoder().encode(operations),forKey:"operations")}
    func confirmed(_ title:String,_ message:String,_ action:String) -> Bool {
        let alert=NSAlert()
        alert.messageText=title
        alert.informativeText=message
        alert.addButton(withTitle:action)
        alert.addButton(withTitle:"Cancelar").keyEquivalent="\u{1b}"
        return alert.runModal() == .alertFirstButtonReturn
    }
    func nameDialog(_ item:Entry?=nil) {
        guard !workspace.transferring else {return}
        guard let root,item != nil || root.isFileURL else {notify("Elige una carpeta para crear otra dentro");return}
        let field=NSTextField(string:item?.name ?? "Carpeta sin título")
        field.frame=NSMakeRect(0,0,320,26)
        let alert=NSAlert()
        alert.messageText=item == nil ? "Nueva carpeta":"Cambiar nombre"
        alert.accessoryView=field
        alert.addButton(withTitle:item == nil ? "Crear":"Renombrar")
        alert.addButton(withTitle:"Cancelar")
        alert.window.initialFirstResponder=field
        guard alert.runModal() == .alertFirstButtonReturn else {return}
        let name=field.stringValue
        do {
            guard Files.valid(name) else {throw LupaError("Nombre no válido")}
            if let item {
                if item.name==name {return}
                record(try Files.move(item.url,to:item.url.deletingLastPathComponent().appendingPathComponent(name),label:"Renombrar"))
            } else {
                try Files.fm.createDirectory(at:root.appendingPathComponent(name),withIntermediateDirectories:false)
            }
            workspace.refreshPanes()
        } catch {NSAlert(error:error).runModal()}
    }
    func trash(_ entries:[Entry]) {
        guard !workspace.transferring, !entries.isEmpty, confirmed("¿Mover a la Papelera?",entries.prefix(5).map(\.name).joined(separator:"\n")+"\n\nTotal: \(entries.count)","Mover a la Papelera") else {return}
        do {for item in entries {record(try Files.move(item.url,to:nil,label:"Papelera"))}}
        catch {NSAlert(error:error).runModal()}
        workspace.refreshPanes()
    }
    func copyFiles() {
        let files=selection.map{$0.url as NSURL}
        guard !files.isEmpty else {return}
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(files)
        notify("Copiado al portapapeles")
    }
    func paste(move:Bool=false) {
        guard let root,root.isFileURL,let files=NSPasteboard.general.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL] else {return}
        transfer(files,to:root,move:move)
    }
    func transferDialog(_ items:[Entry],move:Bool) {
        guard !items.isEmpty, !transferring else {return}
        if move { present(.move,items:items);return }
        let p=NSOpenPanel()
        p.directoryURL = virtual ? lastFolder : root
        p.canChooseFiles=false;p.canChooseDirectories=true;p.canCreateDirectories=true;p.prompt=move ? "Mover":"Copiar"
        if p.runModal() == .OK,let url=p.url {transfer(items.map(\.url),to:url,move:move)}
    }
    func runReview(_ mode:SectionMode) {
        organizerTask?.cancel()
        section=mode
        repeatedApps=[]
        proposals=[]
        guard mode != .history && mode != .files,let root else {organizing=false;return}
        if virtual && mode == .review {
            navigate(Place.shortcuts[0].url)
            runReview(.review)
            return
        }
        if directOnly {
            section = .files;organizing=false
            notify("Elige primero una carpeta de trabajo")
            return
        }
        organizing=true
        let rules=enabledRules,excluded=excluded
        let collection = virtual ? (root==Place.recent ? matches:visibleIndex):nil
        if let collection,collection.isEmpty {
            section = .files;organizing=false
            if !busy {scan()}
            notify("Espera a que se lea la ubicación y vuelve a intentarlo")
            return
        }
        organizerTask=Task.detached(priority:.utility) { [weak self] in
            do {
                var report=try collection.map{ScanReport(entries:$0)} ?? Scanner.scan(root,hidden:false,direct:mode == .review,excluded:excluded)
                let appLocation = root.path == Place.applications.path
                var apps = [RepeatedApp]()
                if mode == .duplicates {
                    var candidates = report.entries
                    if appLocation {
                        for folder in [Place.systemApps, Place.home.appendingPathComponent("Applications", isDirectory:true)] {
                            guard Files.fm.fileExists(atPath: folder.path),
                                  !excluded.contains(where:{folder.path == $0 || folder.path.hasPrefix($0 + "/")}) else { continue }
                            let extra = try Scanner.scan(folder, hidden:false, excluded:excluded)
                            candidates += extra.entries
                            report.firstError = report.firstError ?? extra.firstError
                        }
                    }
                    apps = try RepeatedApp.find(in:candidates)
                }
                let plans:[Proposal]
                switch mode {
                case .duplicates:plans=try Files.duplicates(report.entries)
                case .heavy:plans=report.entries.filter{($0.bytes ?? 0)>0}.sorted{($0.bytes ?? 0)>($1.bytes ?? 0)}.prefix(100).map{Proposal(entry:$0,rule:nil,keeper:nil)}
                default:plans=Files.plans(report.entries,rules:rules)
                }
                try Task.checkCancellation()
                DispatchQueue.main.async { [weak self, apps] in
                    guard let self,self.root==root,self.section==mode else {return}
                    self.repeatedApps=apps
                    self.proposals=plans;self.organizing=false
                    if let issue=report.firstError {self.issue=issue}
                }
            } catch is CancellationError {} catch {
                DispatchQueue.main.async { [weak self] in self?.organizing=false;NSAlert(error:error).runModal() }
            }
        }
    }
    func applyPlans(_ plans:[Proposal], automatic:Bool=false) {
        guard !plans.isEmpty, !transferring else {return}
        if !automatic && !confirmed(plans[0].keeper == nil ? "¿Organizar \(plans.count) archivos?":"¿Enviar la copia a la Papelera?",plans.prefix(5).map{$0.entry.name+" → "+($0.rule?.rawValue ?? "Papelera")}.joined(separator:"\n"),"Continuar") {return}
        organizing=true
        transferring=true
        Task.detached(priority:.utility) { [weak self] in
            do {
                for p in plans {
                    let op=try Files.apply(p)
                    DispatchQueue.main.async { [weak self] in self?.record(op) }
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    if automatic {self?.issue=error.localizedDescription} else {NSAlert(error:error).runModal()}
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else {return}
                self.organizing=false
                self.transferring=false
                self.scan()
                if [.duplicates,.review].contains(self.section) {self.runReview(self.section)}
            }
        }
    }
    func automaticReview() {
        guard sheet==nil,autoOrganize,!organizing,!transferring,let start=defaults?.object(forKey:"autoStart") as? Date else {return}
        let rules=enabledRules,excluded=excluded
        Task.detached(priority:.utility) { [weak self] in
            guard let items=try? Scanner.scan(Place.shortcuts[0].url,hidden:false,direct:true,excluded:excluded).entries else {return}
            let eligible = items.filter { entry in
                !((entry.kind == .document || entry.ext == "markdown") && Extraction.supported(entry,ocr:false))
            }
            let plans=Files.plans(eligible,rules:rules,after:start)
            DispatchQueue.main.async { [weak self] in
                guard let self,self.sheet==nil,self.autoOrganize,!self.organizing,!self.transferring,self.enabledRules==rules else {return}
                self.applyPlans(plans,automatic:true)
            }
        }
    }
}

extension Model {
    func excludeFolder() {
        let picker=NSOpenPanel()
        picker.canChooseFiles=false
        picker.canChooseDirectories=true
        picker.prompt="Excluir del índice"
        guard picker.runModal() == .OK,let url=picker.url else {return}
        let previous=root
        excluded.append(url.resolvingSymlinksInPath().path)
        defaults?.set(excluded,forKey:"excluded")
        clearIndex()
        if let previous {choose(previous)}
    }
}
