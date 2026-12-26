import SwiftUI

enum Naming:String,CaseIterable {
    case numbered="Numerar", replace="Reemplazar", edges="Añadir texto", smart="Sugerir nombres"
}
struct NameRecipe:Equatable {
    var mode=Naming.numbered
    var first=""
    var second=""
    var start=1

    func name(_ item:Entry,index:Int,ocr:Bool,topics:[CustomTopic])->String {
        let hasExtension = item.kind != .folder && !item.ext.isEmpty
        let stem=hasExtension ? (item.name as NSString).deletingPathExtension:item.name
        let suffix=hasExtension ? "."+(item.name as NSString).pathExtension:""
        let base:String
        switch mode {
        case .numbered:base=first.trimmingCharacters(in:.whitespaces)+" "+String(format:"%03d",start+index)
        case .replace:base=stem.replacingOccurrences(of:first,with:second)
        case .edges:base=first+stem+second
        case .smart:base=SmartTitle.suggest(item,ocr:ocr,topics:topics)
        }
        guard Files.valid(base) else {return ""}
        return base+suffix
    }
}

struct BatchChange:Identifiable {
    let entry:Entry
    let inode:UInt64
    let destination:URL
    var id:String {entry.path}
}

struct BatchPlan {
    var changes=[BatchChange]()
    var newFolder:URL?
    var label="Mover"
    var warning:String?
    static func safe(_ name:String)->Bool {
        Files.valid(name) && name.utf8.count<=255 && !name.hasPrefix(".") &&
        !name.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains)
    }
    static func create(_ request:WorkspaceRequest,recipe:NameRecipe,ocr:Bool,topics:[CustomTopic],excluded:[String]) throws -> BatchPlan {
        var items=request.items
        guard let first=items.first else {throw LupaError("Selecciona al menos un elemento.")}
        var plan=BatchPlan()
        var folder:URL?
        switch request.action {
        case .flatten:
            guard first.kind == .folder,items.count==1,first.url.path != "/",
                  first.url.resolvingSymlinksInPath().path == first.path,
                  !excluded.contains(where:{first.path==$0 || first.path.hasPrefix($0+"/")}) else {throw LupaError("Elige una carpeta accesible.")}
            let metadata=try first.url.resourceValues(forKeys:[.isPackageKey,.isDirectoryKey,.isSymbolicLinkKey])
            guard metadata.isDirectory==true,metadata.isPackage != true,metadata.isSymbolicLink != true else {throw LupaError("Elige una carpeta normal.")}
            folder=first.url
            plan.label="Extraer"
            let report=try Scanner.scan(first.url,hidden:false,excluded:excluded)
            plan.warning=report.firstError
            items=report.entries.filter { item in
                item.parent != first.path && item.kind != .folder && item.bytes != nil &&
                !["partial","download","tmp","crdownload","part"].contains(item.ext) &&
                (try? item.url.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile)==true
            }.sorted{$0.path<$1.path}
        case .group:
            guard Set(items.map(\.parent)).count==1, safe(recipe.first) else {throw LupaError("Escribe un nombre válido para una carpeta nueva.")}
            folder=first.url.deletingLastPathComponent().appendingPathComponent(recipe.first,isDirectory:true)
            guard !Files.fm.fileExists(atPath:folder!.path) else {throw LupaError("Ya existe esa carpeta. Elige otro nombre.")}
            plan.newFolder=folder
            plan.label="Agrupar"
        case .rename:
            plan.label="Renombrar"
            if [.numbered,.replace].contains(recipe.mode),recipe.first.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                throw LupaError("Escribe el texto para generar los nombres.")
            }
            let parents=Set(items.filter{$0.kind == .folder}.map(\.path))
            if !parents.isEmpty {
                for item in items {
                    var path=item.parent
                    while path != "/" && !path.isEmpty {
                        if parents.contains(path) {throw LupaError("Renombra por separado la carpeta y los archivos de su interior.")}
                        path=(path as NSString).deletingLastPathComponent
                    }
                }
            }
        default:throw LupaError("Operación desconocida.")
        }
        var reserved=Set<String>()
        var numbers=[String:Int]()
        for (index,item) in items.enumerated() {
            try Task.checkCancellation()
            let name=request.action == .rename ? autoreleasepool { recipe.name(item,index:index,ocr:ocr,topics:topics) } : item.name
            if request.action == .rename && name==item.name {continue}
            guard safe(name),let inode=OperationRecord.number(item.url) else {throw LupaError("Nombre no válido o archivo inaccesible · "+item.name)}
            let parent=folder ?? item.url.deletingLastPathComponent()
            let desired=parent.appendingPathComponent(name,isDirectory:item.kind == .folder)
            var target=desired
            let key=desired.path.lowercased()
            let ext=item.kind == .folder ? "":(name as NSString).pathExtension
            let base=ext.isEmpty ? name:(name as NSString).deletingPathExtension
            var next=numbers[key] ?? 2
            while reserved.contains(target.path.lowercased()) || Files.fm.fileExists(atPath:target.path) {
                try Task.checkCancellation()
                let candidate=base+" \(next)"+(ext.isEmpty ? "":"."+ext)
                guard safe(candidate) else {throw LupaError("Nombre demasiado largo · "+name)}
                target=parent.appendingPathComponent(candidate,isDirectory:item.kind == .folder)
                next+=1
            }
            numbers[key]=next
            reserved.insert(target.path.lowercased())
            plan.changes.append(BatchChange(entry:item,inode:inode,destination:target))
        }
        return plan
    }

    func apply()->TransferResult {
        var result=TransferResult()
        if let folder=newFolder {
            do {
                guard folder.deletingLastPathComponent().resolvingSymlinksInPath().path == folder.deletingLastPathComponent().path else {throw LupaError("El destino ha cambiado.")}
                try Files.fm.createDirectory(at:folder,withIntermediateDirectories:false)
                result.createdFolder=folder.path
                result.createdInode=OperationRecord.number(folder)
            } catch {result.failed(folder.path,error);return result}
        }
        for change in changes {
            let item=change.entry, destination=change.destination
            do {
                let info=try item.url.resourceValues(forKeys:[.contentModificationDateKey,.fileSizeKey])
                let parent=destination.deletingLastPathComponent()
                guard parent.resolvingSymlinksInPath().path==parent.path,
                      item.url.deletingLastPathComponent().resolvingSymlinksInPath().path==item.parent,
                      Files.numberMatches(item.url,change.inode),info.contentModificationDate==item.modified,
                      item.bytes == nil || info.fileSize==item.bytes,
                      !Files.fm.fileExists(atPath:destination.path) else {throw LupaError("El origen o el destino ha cambiado. Revisa de nuevo.")}
                result.records.append(try Files.move(item.url,to:destination,label:label))
                result.completed+=1
            } catch {result.failed(item.path,error)}
        }
        if result.completed==0,let path=result.createdFolder,let inode=result.createdInode,Files.numberMatches(URL(fileURLWithPath:path),inode) { _ = rmdir(path) }
        return result
    }
}
extension Model {
    func runBatch(_ plan:BatchPlan) {
        guard !transferring,!plan.changes.isEmpty else {return}
        sheet=nil
        transferring=true
        notify(plan.label+"…")
        Task.detached(priority:.userInitiated) { [weak self] in
            let result=plan.apply()
            DispatchQueue.main.async { [weak self] in
                guard let self else {return}
                if var record=OperationRecord.group(result.records) {
                    record.action=plan.label+" · \(result.completed)"
                    record.createdFolder=result.createdFolder
                    record.createdInode=result.createdInode
                    self.record(record)
                }
                self.finishTransfer(result,message:plan.label+" · \(result.completed)")
            }
        }
    }
}

struct BatchReview:View {
    @ObservedObject var model:Model
    let request:WorkspaceRequest
    @ViewState private var recipe=NameRecipe()
    @ViewState private var preview:BatchPlan?
    @ViewState private var lastRecipe:NameRecipe?
    @ViewState private var issue:String?
    @FocusState private var editing:Bool
    private var valid:Bool { lastRecipe==recipe && preview?.changes.isEmpty == false }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            switch request.action {
            case .group:
                TextField("Nombre de la nueva carpeta",text:$recipe.first).focused($editing)
            case .rename:
                Picker("Método",selection:$recipe.mode) {
                    ForEach(Naming.allCases,id:\.self) {Text($0.rawValue).tag($0)}
                }.labelsHidden().pickerStyle(.segmented)
                HStack {
                    if recipe.mode != .smart {
                        TextField(recipe.mode == .numbered ? "Nombre base" : (recipe.mode == .replace ? "Buscar":"Prefijo"),text:$recipe.first).focused($editing)
                        if recipe.mode == .numbered {
                            Stepper("Empezar en \(recipe.start)",value:$recipe.start,in:0...99999)
                        } else {TextField(recipe.mode == .replace ? "Sustituir por":"Sufijo",text:$recipe.second)}
                    } else {Text("Usa el texto local, el tipo y la fecha. Revisa las sugerencias antes de aplicarlas.").foregroundStyle(.secondary)}
                }
            default:
                Text("Se subirán los archivos de las subcarpetas a «\(request.items.first?.name ?? "")». Se conservan las carpetas, los paquetes, los ocultos y los enlaces.").foregroundStyle(.secondary)
            }
            Divider()
            if let issue {
                Text(issue).foregroundStyle(.secondary)
                Spacer()
            } else if let preview,lastRecipe==recipe {
                if let warning=preview.warning {Text(warning).font(.caption).foregroundStyle(.orange).lineLimit(2)}
                if preview.changes.isEmpty {ContentUnavailableView("Sin cambios",systemImage:"folder")}
                else {
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:10) {
                            ForEach(preview.changes) { change in
                                HStack {
                                    Text(request.action == .flatten ? (change.entry.parent as NSString).lastPathComponent+"/"+change.entry.name:change.entry.name)
                                        .frame(maxWidth:.infinity,alignment:.leading).help(change.entry.path)
                                    Image(systemName:"arrow.right").foregroundStyle(.secondary)
                                    Text((request.action == .group ? recipe.first+"/":"")+change.destination.lastPathComponent)
                                        .frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(Color.lupa).help(change.destination.path)
                                }.lineLimit(1).truncationMode(.middle)
                                Divider()
                            }
                        }
                    }
                }
            } else {ProgressView("Preparando vista previa…").frame(maxWidth:.infinity,maxHeight:.infinity)}
            HStack {
                Text("Los nombres repetidos se numeran. Puedes deshacer el lote en Historial.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button((preview?.label ?? "Aplicar")+" \(preview?.changes.count ?? 0)") {
                    if let preview,valid {model.runBatch(preview)}
                }.keyboardShortcut(.defaultAction).disabled(!valid)
            }
        }.padding(20)
        .onAppear {editing=true}
        .task(id:recipe) {
            let input=recipe,ocr=model.ocr,topics=model.topics,excluded=model.excluded,request=request
            issue=nil;preview=nil;lastRecipe=nil
            do {
                try await Task.sleep(nanoseconds:140_000_000)
                let worker=Task.detached(priority:.userInitiated) {
                    try BatchPlan.create(request,recipe:input,ocr:ocr,topics:topics,excluded:excluded)
                }
                let result=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
                try Task.checkCancellation()
                preview=result;lastRecipe=input
            } catch {if !Task.isCancelled {issue=error.localizedDescription}}
        }
    }
}
