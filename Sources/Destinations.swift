import SwiftUI

enum DestinationSearch {
    static func suggestions(for first:Entry,history:[OperationRecord])->[URL] {
        let tokens=Set(first.tokens.filter{$0.count>=3 && $0 != first.ext && !$0.allSatisfy(\.isNumber)})
        var weights=[String:Int]()
        for operation in history.prefix(120) {
            var perMove=[String:Int]()
            for member in (operation.members ?? [operation]).prefix(100) {
                guard member.action.hasPrefix("Mover") || member.action.hasPrefix("Clasificar") else {continue}
                let name=(member.old as NSString).lastPathComponent
                let dest=(member.new as NSString).deletingLastPathComponent
                guard !dest.isEmpty, dest != first.parent, !dest.contains("/.Trash"),
                      (name as NSString).pathExtension.lowercased()==first.ext else {continue}
                let common=tokens.intersection(terms(normalized(name))).count
                perMove[dest]=max(perMove[dest] ?? 0,1+common*4)
            }
            for (dest,score) in perMove { weights[dest,default:0]+=score }
        }
        return weights.filter{$0.value>=2}.sorted{a,b in a.value==b.value ? a.key<b.key : a.value>b.value}
            .prefix(8).map{URL(fileURLWithPath:$0.key,isDirectory:true)}
    }
    static func allowed(_ url:URL,blocked:Set<String>,excluded:[String])->Bool {
        guard url.isFileURL,!excluded.contains(where:{url.path==$0 || url.path.hasPrefix($0+"/")}) else {return false}
        var path=url.path
        while !path.isEmpty && path != "/" {
            if blocked.contains(path) {return false}
            path=(path as NSString).deletingLastPathComponent
        }
        return true
    }
    static func folders(roots:[URL],blocked:Set<String>,excluded:[String],depth:Int?=nil) throws -> [Entry] {
        var seen=Set<String>(),found=[Entry]()
        let keys:Set<URLResourceKey>=[.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey]
        for root in roots {
            try Task.checkCancellation()
            guard root.isFileURL,root.path != "/",allowed(root,blocked:blocked,excluded:excluded),
                  seen.insert(root.path).inserted else {continue}
            guard let walk=Files.fm.enumerator(at:root,includingPropertiesForKeys:Array(keys),
                options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{_,_ in !Task.isCancelled}) else {continue}
            while let url=walk.nextObject() as? URL {
                try Task.checkCancellation()
                guard let info=try? url.resourceValues(forKeys:keys),info.isDirectory==true else {continue}
                if info.isSymbolicLink==true || info.isPackage==true || ["node_modules","DerivedData"].contains(url.lastPathComponent)
                    || url.path==Place.home.path+"/Library" || excluded.contains(url.path) || blocked.contains(url.path)
                    || !seen.insert(url.path).inserted { walk.skipDescendants();continue }
                found.append(Entry(path:url.path,folder:true))
                if let depth,walk.level>=depth {walk.skipDescendants()}
            }
        }
        return found
    }
}

struct DestinationPicker:View {
    @ObservedObject var model:Model
    let items:[Entry]
    @ViewState private var text=""
    @ViewState private var folders=[Entry]()
    @ViewState private var results=[Entry]()
    @ViewState private var learned=Set<String>()
    @ViewState private var selected:String?
    @ViewState private var ready=false
    @ViewState private var initialReady=false
    @ViewState private var expand=false
    @ViewState private var last:String?
    @FocusState private var focus:Bool
    private var chosen:Entry? { results.first(where:{$0.path==selected}) }
    private func move(_ folder:URL) {
        model.sheet=nil
        model.transfer(items.map(\.url),to:folder,move:true)
    }
    private func manually() {
        let picker=NSOpenPanel()
        picker.canChooseFiles=false
        picker.canChooseDirectories=true
        picker.canCreateDirectories=true
        picker.prompt="Mover aquí"
        if picker.runModal() == .OK,let url=picker.url {move(url)}
    }
    private func next(_ delta:Int) {
        let index=results.firstIndex(where:{$0.path==selected}) ?? -1
        if !results.isEmpty {selected=results[min(max(0,index+delta),results.count-1)].path}
    }
    var body:some View {
        VStack(spacing:12) {
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(Color.lupa)
                TextField("Busca una carpeta, por ejemplo Física",text:$text).textFieldStyle(.plain)
                    .focused($focus).onSubmit {if let chosen,last==text {move(chosen.url)}}
                    .onKeyPress(.downArrow){next(1);return .handled}
                    .onKeyPress(.upArrow){next(-1);return .handled}
                if (expand && !ready) || last != text {ProgressView().controlSize(.small)}
            }.padding(12).background(.quaternary,in:RoundedRectangle(cornerRadius:10))
            if results.isEmpty {
                ContentUnavailableView(ready ? "Sin carpetas coincidentes":"Buscando carpetas…",systemImage:"folder")
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing:3) {
                            ForEach(results,id:\.path) { result in
                                HStack {
                                    Image(systemName:"folder.fill").foregroundStyle(Color.lupa)
                                    VStack(alignment:.leading,spacing:3) {
                                        Text(Place.title(result.url)).fontWeight(.medium)
                                        Text((result.path as NSString).abbreviatingWithTildeInPath).font(.caption).foregroundStyle(.secondary)
                                    }.lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    if learned.contains(result.path) { Label("Por tu historial",systemImage:"sparkles").font(.caption).foregroundStyle(Color.lupa) }
                                }.padding(9).background(chosen?.path==result.path ? Color.lupa.opacity(0.13):.clear,in:RoundedRectangle(cornerRadius:8))
                                .contentShape(Rectangle()).id(result.path)
                                .onTapGesture(count:2) {move(result.url)}
                                .onTapGesture {selected=result.path}
                            }
                        }
                    }.onChange(of:selected) {_,path in if let path {reader.scrollTo(path)}}
                }
            }
            HStack {
                Button("Otra carpeta…",action:manually)
                Spacer()
                Button("Mover \(items.count) aquí") {if let chosen {move(chosen.url)}}.keyboardShortcut(.defaultAction)
                    .disabled(chosen==nil || last != text)
            }
        }.padding(20).onAppear {focus=true}
        .onChange(of:text) {_,value in
            if !value.isEmpty {expand=true}
        }
        .task {
            guard let first=items.first else {return}
            let blocked=Set(items.filter{$0.kind == .folder}.map(\.path))
            let excluded=model.excluded,history=model.style.learn ? model.operations:[]
            let parents=Set(items.map(\.parent))
            let favorites=model.favorites.map{URL(fileURLWithPath:$0,isDirectory:true)}
            let initial=model.panes.compactMap{$0.root}+favorites+model.destinations.map(\.url)+model.locations.map(\.url)
            let local=model.visibleIndex, peer=model.peers.flatMap{$0.visibleIndex}
            let quick=await Task.detached(priority:.userInitiated) { ()->([Entry],Set<String>) in
                let historyFolders=DestinationSearch.suggestions(for:first,history:history)
                var known=Set<String>()
                let candidates=(historyFolders+initial).compactMap { url -> Entry? in
                    guard DestinationSearch.allowed(url,blocked:blocked,excluded:excluded),
                          parents.count>1 || !parents.contains(url.path),known.insert(url.path).inserted,
                          Files.fm.fileExists(atPath:url.path) else {return nil}
                    return Entry(path:url.path,folder:true)
                }
                let visible=(local+peer).filter{$0.kind == .folder && (parents.count>1 || !parents.contains($0.path)) &&
                    !blocked.contains($0.path) && known.insert($0.path).inserted &&
                    (blocked.isEmpty || DestinationSearch.allowed($0.url,blocked:blocked,excluded:excluded))}
                return (candidates+visible,Set(historyFolders.map(\.path)))
            }.value
            guard !Task.isCancelled else {return}
            folders=quick.0
            learned=quick.1
            initialReady=true
        }
        .task(id:expand && initialReady) {
            guard expand,initialReady,!ready else {return}
            let blocked=Set(items.filter{$0.kind == .folder}.map(\.path))
            let parents=Set(items.map(\.parent))
            let excluded=model.excluded+[LocalIndex.directory.path]
            let roots=model.globalSources + model.panes.compactMap{$0.root}.filter{$0.path.hasPrefix("/Volumes/")}
            let initial=folders
            let highlights=model.customRoots ?? (Array(Place.shortcuts.prefix(3)).map(\.url)+[Place.personal[0].url])
            let fast=Task.detached(priority:.userInitiated) {
                let more=try DestinationSearch.folders(roots:highlights,blocked:blocked,excluded:excluded,depth:3)
                let seen=Set(initial.map(\.path))
                return initial+more.filter{!seen.contains($0.path) && (parents.count>1 || !parents.contains($0.path))}
            }
            if let quick=try? await withTaskCancellationHandler(operation:{try await fast.value},onCancel:{fast.cancel()}) {folders=quick}
            guard !Task.isCancelled else {return}
            let worker=Task.detached(priority:.utility) {
                let more=try DestinationSearch.folders(roots:roots,blocked:blocked,excluded:excluded)
                let seen=Set(initial.map(\.path))
                return initial+more.filter{!seen.contains($0.path) && (parents.count>1 || !parents.contains($0.path))}
            }
            if let full=try? await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()}) {folders=full}
            ready=true
        }
        .task(id:"\(folders.count)·"+text) {
            let input=text,list=folders
            let query=Query(input)
            let worker=Task.detached(priority:.userInitiated) { () throws -> [Entry] in
                if query.phrase.isEmpty {return Array(list.prefix(80))}
                try await Task.sleep(nanoseconds:50_000_000)
                let hits=try query.results(in:list)
                var aliases=[String:String]()
                for place in Place.known where place.url.isFileURL { aliases[place.url.path]=place.name }
                let translated=list.filter { item in
                    guard let display=aliases[item.path] else {return false}
                    return query.rank(Entry(path:"/"+display,folder:true)) != nil
                }
                let keys=Set(translated.map(\.path))
                return Array((translated+hits.filter{!keys.contains($0.path)}).prefix(100))
            }
            if let hits=try? await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()}),!Task.isCancelled {
                if last != input || !hits.contains(where:{$0.path==selected}) { selected=query.phrase.isEmpty ? nil:hits.first?.path }
                results=hits;last=input
            }
        }
    }
}
