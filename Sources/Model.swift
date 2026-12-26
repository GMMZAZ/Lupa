import AppKit
import Combine

// One instance per immutable scan snapshot. Store positions rather than copying paths.
final class PathLookup {
    private let lock=NSLock()
    private var slots=[Int32]()
    func stamps(in entries:[Entry],for hits:[Entry]) throws -> [String:Date] {
        lock.lock()
        defer {lock.unlock()}
        try Task.checkCancellation()
        var result=[String:Date]()
        guard !entries.isEmpty else {return result}
        if slots.isEmpty {
            var capacity=1
            while capacity<entries.count*2 {capacity*=2}
            var table=[Int32](repeating:-1,count:capacity)
            for i in entries.indices {
                if i%2048==0 {try Task.checkCancellation()}
                var j=entries[i].path.hashValue & (capacity-1)
                while table[j]>=0 {j=(j+1) & (capacity-1)}
                table[j]=Int32(i)
            }
            slots=table
        }
        let mask=slots.count-1
        for hit in hits {
            var j=hit.path.hashValue & mask
            while slots[j]>=0 {
                let i=Int(slots[j])
                if entries[i].path==hit.path {result[hit.path]=entries[i].modified}
                j=(j+1) & mask
            }
        }
        return result
    }
}

struct Place: Identifiable {
    let name: String
    let icon: String
    let url: URL
    var id: String { url.path }
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let shortcuts: [Place] = [
        Place(name: "Descargas", icon: "arrow.down.circle", url: home.appendingPathComponent("Downloads")),
        Place(name: "Documentos", icon: "doc.text", url: home.appendingPathComponent("Documents")),
        Place(name: "Escritorio", icon: "desktopcomputer", url: home.appendingPathComponent("Desktop")),
        Place(name: "Carpeta personal", icon: "house", url: home)
    ]
    static func title(_ url: URL) -> String {
        if let title=builtIn(url) {return title}
        if url.path=="/" {return volume(url).name}
        return FileManager.default.displayName(atPath: url.path)
    }
}

// Keep selection changes local to AppKit and the footer. Rebuilding the whole
// browser on every click or marquee step makes large folders feel sluggish.
final class SelectionInfo: ObservableObject {
    @Published private(set) var count = 0
    @Published private(set) var item:Entry?
    private var pending = false

    func update(_ model: Model?) {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self, weak model] in
            guard let self, let model else { return }
            self.pending = false
            let count = model.showGrid ? model.grid?.selectionIndexPaths.count : model.table?.numberOfSelectedRows
            if self.count != count ?? 0 { self.count = count ?? 0 }
            let entry = count == 1 ? model.selection.first : nil
            if self.item?.path != entry?.path || self.item?.modified != entry?.modified || self.item?.passage != entry?.passage {
                self.item = entry
            }
        }
    }
}

final class Model: ObservableObject {
    @Published var style = LayoutOptions() {
        willSet {
            if style.stacked != newValue.stacked {panes.forEach{$0.rememberSelection()}}
        }
        didSet {
            Accent.select(style)
            if let data = try? JSONEncoder().encode(style) { defaults?.set(data,forKey:"layout250") }
            peers.forEach{$0.style=style}
        }
    }
    @Published var sheet: WorkspaceRequest?
    @Published private(set) var peers=[Model]()
    @Published var focusedPane:ObjectIdentifier?
    var panes:[Model] {[self]+peers}
    var second:Model? {peers.first}
    weak var owner: Model?
    @Published var topics = [CustomTopic]() {
        didSet { defaults?.set(try? JSONEncoder().encode(topics),forKey:"topics250") }
    }
    @Published var desktopPlans = [Proposal]()
    var desktopTask:Task<Void,Never>?
    @Published var scope: Scope = .both {didSet {search()}}
    @Published var indexing = ""
    @Published var ocr = false
    @Published var back = [URL]()
    @Published var forward = [URL]()
    @Published var finderPlaces=Place.standardFavorites
    @Published var volumes=[Place]()
    @Published var providers=[Place]()
    @Published var extraSources=[String]()
    @Published var lastFolder:URL?
    private let sourceOverride:[URL]?
    var customRoots:[URL]? {sourceOverride}
    @Published var favorites = [String]()
    @Published var tabs = [URL]()
    @Published var currentTab = 0
    let selectionInfo = SelectionInfo()
    @Published var transferring = false
    @Published var section: SectionMode = .files
    @Published var showGrid = false {
        willSet { if newValue != showGrid {rememberSelection()} }
        didSet {owner?.objectWillChange.send()}
    }
    private var retainedIndexes: (revision:Int, indexes:IndexSet)?
    func rememberSelection() {
        guard !searching else {return}
        if showGrid,let grid,grid.revision==revision {
            retainedIndexes=(revision,grid.selectionIndexes)
        } else if !showGrid,let table,table.revision==revision {
            retainedIndexes=(revision,table.selectedRowIndexes)
        }
    }
    func recoverSelection()->IndexSet? {
        defer {retainedIndexes=nil}
        guard let retainedIndexes,retainedIndexes.revision==revision else {return nil}
        return retainedIndexes.indexes
    }
    @Published var organizing = false
    @Published var proposals = [Proposal]()
    @Published var repeatedApps = [RepeatedApp]()
    @Published var operations = [OperationRecord]()
    @Published var autoOrganize = false
    @Published var enabledRules = Set(Rule.allCases)
    @Published var excluded = [String]()
    @Published var hotKey = false
    var organizerTask: Task<Void,Never>?
    @Published var studyLoaded = false
    @Published var studyPlans = [StudyPlan]()
    @Published var studyUncertain = 0
    @Published var studyMessage: String?
    var studyCache = [String: StudyInboxResult.Analysis]()
    var studyTask: Task<Void,Never>?
    var previousApp: NSRunningApplication?
    var toggleHUD: (() -> Void)?
    var runCommand: ((Command)->Void)?
    var visibleIndex: [Entry] { report.entries }
    var indexURL: URL? {
        guard let root else {return nil}
        if global {
            let key=(globalSources.map(\.path).sorted()+["--"]+excluded.sorted()).joined(separator:"\u{0}")
            return LocalIndex.collection("mac|"+key,hidden:hidden,ocr:ocr)
        }
        if root==Place.shared {return LocalIndex.collection("icloud-shared",hidden:hidden,ocr:ocr)}
        return LocalIndex.location(root,hidden:hidden,ocr:ocr)
    }
    @Published private(set) var root: URL?
    @Published var text = "" { didSet { if text != oldValue { search() } } }
    @Published var kind = Kind.all { didSet { search() } }
    @Published var order = Order.best { didSet { search() } }
    @Published var exact = false { didSet { search() } }
    @Published private(set) var hidden = false
    @Published private(set) var busy = false
    @Published private(set) var searching = false
    @Published private(set) var indexed = 0
    @Published var issue: String?
    @Published private(set) var matches: [Entry] = []
    private(set) var photoIndexes = IndexSet()
    @Published private(set) var revision = 0
    @Published var toast: String?
    @Published var focusToken = 0
    @Published var resumeTyping = 0

    @Published var sidebarWidth:CGFloat = 198
    weak var handle:ResizeHandle?
    weak var grid:FileCollection?
    weak var table: ResultsTable?
    private(set) var pathLookup=PathLookup()
    private var report = ScanReport() { didSet {pathLookup=PathLookup()} }
    private var syncedRevision:UUID?
    private var watchers=[Watcher]()
    private var refresh: DispatchWorkItem?
    private var dirty = false
    private var waitingForQuery=false
    func prepareQuickSearch() {if waitingForQuery {scan()}}
    private var pendingPaths = Set<String>()
    private var needsFullScan = false
    private(set) var destinations = [Entry]()
    private var children = [Entry]()
    static func folderDestinations(_ entries:[Entry],virtual:Bool)->[Entry] {
        virtual ? [] : entries.filter { $0.kind == .folder }.sorted { $0.key < $1.key }
    }
    private func setChildren(_ entries:[Entry],destinations:[Entry]) {
        children=entries;self.destinations=destinations
    }
    var directOnly:Bool {
        guard let root else {return false}
        return ["/","/Users","/Volumes","/System","/Library","/private","/System/Volumes/Data"].contains(root.path)
    }
    private var rescanDelay: TimeInterval = 1
    private var scanID = 0
    private var queryID = 0
    private var scanTask: Task<Void, Never>?
    private var queryTask: Task<Void, Never>?
    private var dismissToast: DispatchWorkItem?
    let defaults: UserDefaults?
    private(set) var keepSelection = false
    private(set) var rowRefresh:RowRefresh?
    var toggleHotKey: (() -> Void)?
    var preview: ((Entry) -> Void)?
    var information: ((Entry) -> Void)?

    init(defaults: UserDefaults? = .standard, sources:[URL]?=nil) {
        sourceOverride=sources
        self.defaults = defaults
        if let data=defaults?.data(forKey:"layout250"),let saved=try? JSONDecoder().decode(LayoutOptions.self,from:data) {style=saved}
        if defaults != nil { Accent.select(style) }
        if let data=defaults?.data(forKey:"topics250"),let saved=try? JSONDecoder().decode([CustomTopic].self,from:data) {topics=saved}
        if let defaults { FolderMarks.shared.restore(defaults) }
        extraSources=defaults?.stringArray(forKey:"extraSources") ?? []
        if let width=defaults?.double(forKey:"sidebarWidth"),width>0 {sidebarWidth=width}
        favorites = defaults?.stringArray(forKey:"favorites") ?? []
        excluded = defaults?.stringArray(forKey:"excluded") ?? []
        ocr = defaults?.bool(forKey:"ocr") ?? false
        showGrid = defaults?.bool(forKey:"grid") ?? false
        autoOrganize = defaults?.bool(forKey:"autoOrganize") ?? false
        if let keys = defaults?.stringArray(forKey:"rules") {enabledRules = Set(keys.compactMap(Rule.init(rawValue:)))}
        if let data = defaults?.data(forKey:"operations"),let history = try? JSONDecoder().decode([OperationRecord].self,from:data) {operations=history}
        hidden = defaults?.bool(forKey: "includeHidden") ?? false
    }

    func restore() {
        updateLocations()
        if let key=defaults?.string(forKey:"virtualLocation"),
           let location=[Place.mac,Place.recent,Place.shared].first(where:{$0.absoluteString==key}) {
            choose(location)
        } else if let path = defaults?.string(forKey:"locationV2"),FileManager.default.fileExists(atPath:path) {
            choose(URL(fileURLWithPath:path,isDirectory:true))
        } else {
            choose(Place.mac,waitForQuery:true)
        }
    }

    func pick() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = false
        picker.showsHiddenFiles = hidden
        picker.prompt = "Buscar aquí"
        picker.directoryURL = virtual ? lastFolder:root
        if picker.runModal() == .OK, let url = picker.url { navigate(url) }
    }

    func navigate(_ folder:URL, recording:Bool = true) {
        if owner != nil && !folder.isFileURL {return}
        if let root, recording && root != folder {back.append(root);forward=[]}
        resetFilters()
        choose(folder)
    }
    func goBack() {
        guard let last = back.popLast() else {return}
        if let root {forward.append(root)}
        navigate(last,recording:false)
    }
    func goForward() {
        guard let next = forward.popLast() else {return}
        if let root {back.append(root)}
        navigate(next,recording:false)
    }
    func newTab(_ url:URL) {
        tabs.append(url)
        switchTab(tabs.count-1)
    }
    func switchTab(_ i:Int) {
        guard tabs.indices.contains(i) else {return}
        currentTab=i
        back=[];forward=[]
        navigate(tabs[i],recording:false)
    }
    func closeTab(_ i:Int) {
        guard tabs.count>1 else {return}
        tabs.remove(at:i)
        if i==currentTab {switchTab(min(i,tabs.count-1))}
        else if i<currentTab {currentTab-=1}
    }
    func toggleFavorite(_ url: URL) {
        if favorites.contains(url.path) {favorites.removeAll{$0==url.path}}
        else {favorites.append(url.path)}
        defaults?.set(favorites,forKey:"favorites")
    }
    func choose(_ folder: URL, waitForQuery:Bool=false) {
        if owner == nil { focusedPane=nil }
        section = .files
        organizerTask?.cancel()
        organizing=false
        repeatedApps=[]
        proposals=[]
        stop()
        if folder.isFileURL {
            let location=folder.standardizedFileURL.resolvingSymlinksInPath()
            root=location
            lastFolder=location
            defaults?.removeObject(forKey:"virtualLocation")
            defaults?.set(location.path,forKey:"locationV2")
        } else {
            root=folder
            defaults?.set(folder.absoluteString,forKey:"virtualLocation")
        }
        if let root {
            if tabs.isEmpty {tabs=[root];currentTab=0}
            else {tabs[currentTab]=root}
        }
        waitingForQuery=waitForQuery
        if let owner {owner.objectWillChange.send()}
        if !waitForQuery {observe();scan()}
        focusToken += 1
    }

    func forget() {
        stop()
        organizerTask?.cancel()
        repeatedApps=[]
        proposals=[];organizing=false
        defaults?.removeObject(forKey: "locationV2")
        defaults?.removeObject(forKey:"virtualLocation")
        lastFolder=nil
        tabs=[];currentTab=0;back=[];forward=[]
        section = .files
        peers.forEach{$0.stop()};peers=[];focusedPane=nil
        root = nil
        text = ""
        kind = .all
        exact = false
        order = .best
    }

    func toggleSplit(at url:URL? = nil) {
        if let url {addPane(at:url)}
        else {setPaneCount(peers.isEmpty ? 2:1)}
    }

    func setPaneCount(_ count:Int) {
        guard (1...4).contains(count),root != nil,sheet==nil else {return}
        section = .files
        guard count != panes.count else {return}
        panes.forEach{$0.rememberSelection()}
        if count < panes.count {
            for peer in peers.dropFirst(count-1) {peer.stop()}
            peers=Array(peers.prefix(count-1))
            if activePane === self {focusedPane=nil}
        } else {
            while panes.count<count {addPane()}
        }
    }

    func closePane(_ peer:Model) {
        guard let i=peers.firstIndex(where:{$0 === peer}) else {return}
        panes.forEach{$0.rememberSelection()}
        if activePane === peer {focusedPane=nil}
        peer.stop()
        peers.remove(at:i)
    }

    func addPane(at url:URL?=nil) {
        guard peers.count<3 else {return}
        panes.forEach{$0.rememberSelection()}
        let source=activePane
        let fallback=source.root.flatMap{$0.isFileURL ? $0:nil} ?? lastFolder ?? Place.shortcuts[0].url
        let peer=Model(defaults:nil,sources:customRoots)
        peer.owner=self
        peer.preview=preview
        peer.information=information
        peer.runCommand=runCommand
        peer.style=style
        peer.excluded=excluded
        peer.hidden=hidden
        peer.showGrid=source.showGrid
        peer.scope = .name
        section = .files
        peers.append(peer)
        peer.navigate(url ?? fallback)
    }

    func showHidden() {
        hidden.toggle()
        peers.forEach{$0.hidden=hidden;$0.scan()}
        defaults?.set(hidden, forKey: "includeHidden")
        if let root { choose(root) }
    }

    private func stop() {
        watchers=[]
        waitingForQuery=false
        setChildren([],destinations:[])
        pendingPaths.removeAll()
        needsFullScan=false
        refresh?.cancel()
        refresh = nil
        rescanDelay = 1
        dirty = false
        scanID += 1
        queryID += 1
        scanTask?.cancel()
        queryTask?.cancel()
        report = ScanReport()
        syncedRevision=nil
        indexed = 0
        issue = nil
        busy = false
        indexing = ""
        searching = false
        matches = []
        rowRefresh=nil
        photoIndexes = []
        revision += 1
    }

    private func observe() {
        guard let root else { return }
        if directOnly {return}
        watchers=scanRoots.compactMap { source in
            Watcher(source, hidden:hidden) { [weak self] paths in
            guard let self else {return}
            if let paths, root != Place.shared {self.pendingPaths.formUnion(paths)} else {self.needsFullScan=true}
            self.changed()
            }
        }
    }

    private func changed() {
        dirty = true
        guard !busy, !transferring, refresh == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.refresh = nil
            if self.dirty && !self.transferring && NSApp.isActive { self.scan(incremental:true) }
        }
        refresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + rescanDelay, execute: work)
    }

    func activated() {
        peers.forEach{$0.activated()}
        if dirty && !busy && !transferring { scan(incremental:true) }
    }

    func clearIndex() {
        forget()
        do {
            if FileManager.default.fileExists(atPath:LocalIndex.directory.path) {
                try FileManager.default.removeItem(at:LocalIndex.directory)
            }
        } catch { NSAlert(error:error).runModal() }
    }

    func scan(incremental:Bool=false, afterTransfer:Bool=false, moved:[OperationRecord]=[]) {
        guard let root, let path=indexURL else {return}
        if waitingForQuery {waitingForQuery=false;observe()}
        let roots=scanRoots, virtual=virtual, collection=virtual || root.path==Place.applications.path
        // Use the actual destination names, including collision suffixes.
        let smallMove = !moved.isEmpty && moved.count < 75
        if smallMove {
            for item in moved {
                pendingPaths.insert(item.old)
                pendingPaths.insert(item.new)
            }
        }
        let changes = ((incremental || smallMove) && !busy && !needsFullScan && pendingPaths.count<150) ? pendingPaths:Set<String>()
        let base=syncedRevision
        syncedRevision=nil
        let apps = root.path == Place.applications.path
        let previous=report, directOnly=directOnly || (owner != nil && !apps), readCache = !apps && (collection || !text.isEmpty)
        pendingPaths.removeAll()
        needsFullScan=false
        scanID += 1
        scanTask?.cancel()
        refresh?.cancel()
        refresh=nil;dirty=false
        busy=true;issue=nil;indexing=""
        let id=scanID, include=hidden, initial=report.entries.isEmpty, useOCR=ocr, excluded=excluded
        let showFolderFirst = afterTransfer && !collection && text.isEmpty
        scanTask = Task.detached(priority:afterTransfer ? .userInitiated : .utility) { [weak self] in
            do {
                let started=Date()
                try Task.checkCancellation()
                if directOnly {
                    let direct=try Scanner.scan(root,hidden:include,direct:true,excluded:excluded)
                    let destinations=Self.folderDestinations(direct.entries,virtual:virtual)
                    DispatchQueue.main.async { [weak self] in
                        guard let self,self.scanID==id else {return}
                        self.setChildren(direct.entries,destinations:destinations);self.report=direct;self.busy=false;self.indexed=direct.entries.count
                        self.issue=direct.firstError
                        self.search()
                    }
                    return
                }
                var canReadCache = initial && readCache
                var directEntries: [Entry]?
                // Render the open directory without waiting for recursive indexing.
                if (initial && !collection) || showFolderFirst {
                    let direct=try Scanner.scan(root,hidden:include,direct:true,excluded:excluded)
                    canReadCache = canReadCache && direct.firstError == nil
                    directEntries = direct.entries
                    let destinations=Self.folderDestinations(direct.entries,virtual:virtual)
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.scanID==id else {return}
                        if initial {self.report=direct;self.indexed=direct.entries.count}
                        self.setChildren(direct.entries,destinations:destinations)
                        if initial || self.text.isEmpty {self.search(preserving:!initial)}
                    }
                }
                try Task.checkCancellation()
                let db = try? LocalIndex(path)
                if canReadCache, let cached = try db?.cached(), !cached.isEmpty {
                    let visible = collection ? Self.collectionRows(cached,root:root):[]
                    let destinations=Self.folderDestinations(visible,virtual:virtual)
                    DispatchQueue.main.async { [weak self] in
                        guard let self,self.scanID==id else {return}
                        if collection {self.setChildren(visible,destinations:destinations)}
                        self.report.entries=cached;self.indexed=cached.count
                        if collection || !self.text.isEmpty { self.search(preserving:true) }
                    }
                }
                let final:ScanReport
                if apps {
                    final = try Scanner.applicationBrowser(hidden: include, excluded: excluded)
                } else if !changes.isEmpty && !previous.entries.isEmpty && root != Place.shared {
                    let updated = try Scanner.update(previous,paths:changes,root:root,otherRoots:Set(roots.map(\.path)),hidden:include,excluded:excluded+[LocalIndex.directory.path])
                    if updated.delta != nil {final=updated}
                    else {final=try Scanner.combined(roots,hidden:include,excluded:excluded)}
                } else {
                    final = try Scanner.combined(roots,hidden:include,excluded:excluded,sharedOnly:root==Place.shared) { partial in
                        DispatchQueue.main.async { [weak self] in
                            guard let self,self.scanID==id else {return}
                            self.indexed=partial.entries.count
                            if !self.text.isEmpty && self.report.entries.count<partial.entries.count && !self.searching {
                                self.report=partial
                                self.search(preserving:true)
                            }
                        }
                    }
                }
                let parent = root.path
                let direct=collection ? Self.collectionRows(final.entries,root:root):final.entries.filter{$0.parent == parent}
                let sameChildren = directEntries.map { Self.sameRows($0, direct) } ?? false
                let destinations=sameChildren ? []:Self.folderDestinations(direct,virtual:virtual)
                try Task.checkCancellation()
                DispatchQueue.main.async { [weak self] in
                    guard let self,self.scanID==id else {return}
                    self.rescanDelay=min(20,max(1,Date().timeIntervalSince(started)))
                    if !sameChildren {self.setChildren(direct,destinations:destinations)}
                    self.report=final
                    self.indexed=final.entries.count;self.busy=false
                    self.issue=final.firstError ?? (self.watchers.count<roots.count ? "No hay avisos de cambios. Actualiza con ⌘R.":nil)
                    if !sameChildren || !self.text.isEmpty { self.search(preserving:true) }
                    if self.dirty {self.changed()}
                }
                guard let db else {throw LupaError("Sin acceso al índice local. Solo se puede buscar por nombre.")}
                let revision=try db.sync(final.entries,ocr:useOCR,base:base,delta:final.delta) { pos,total in
                    DispatchQueue.main.async { [weak self] in
                        guard let self,self.scanID==id else {return}
                        self.indexing=pos==total ? "" : "Contenido · "+String(pos)+" de "+String(total)
                        // Solo las consultas que usan contenido aprovechan el texto recién indexado;
                        // las de solo nombre y las exactas producen siempre los mismos resultados.
                        if !self.text.isEmpty && self.scope != .name && !self.exact && (!self.searching || pos==total) {self.search(preserving:true)}
                    }
                }
                if final.failures==0 {
                    DispatchQueue.main.async { [weak self] in
                        guard let self,self.scanID==id else {return}
                        self.syncedRevision=revision
                    }
                }
            } catch is CancellationError {
                DispatchQueue.main.async { [weak self] in
                    guard let self,self.scanID==id else {return}
                    self.busy=false;self.indexing=""
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard let self,self.scanID==id else {return}
                    self.busy=false;self.indexing="";self.issue=error.localizedDescription
                }
            }
        }
    }

    static func collectionRows(_ entries:[Entry],root:URL)->[Entry] {
        if root==Place.mac {return []}
        if root==Place.recent {
            return recentRows(entries,limit:250)
        }
        return entries
    }

    // Los recientes sin ordenar todo el índice. Reproduce exactamente el orden
    // estable por fecha (descendente) del filtro con sorted + prefix de antes.
    private static func recentRows(_ entries:[Entry],limit:Int)->[Entry] {
        var heap=[Double]()
        heap.reserveCapacity(limit+1)
        var seen=0
        func sink(_ start:Int) {
            var i=start
            while true {
                var small=i
                let left=2*i+1, right=left+1
                if left<heap.count, heap[left]<heap[small] {small=left}
                if right<heap.count, heap[right]<heap[small] {small=right}
                if small==i {return}
                heap.swapAt(i,small); i=small
            }
        }
        for entry in entries where entry.kind != .folder && entry.ext != "app" {
            let time=entry.modified.timeIntervalSince1970
            seen+=1
            if heap.count<limit {
                heap.append(time)
                var i=heap.count-1
                while i>0 {
                    let parent=(i-1)/2
                    if heap[parent]<=heap[i] {break}
                    heap.swapAt(i,parent); i=parent
                }
            } else if time>heap[0] {
                heap[0]=time; sink(0)
            }
        }
        func byDate(_ a:(Entry,Int), _ b:(Entry,Int)) -> Bool {
            a.0.modified>b.0.modified || (a.0.modified==b.0.modified && a.1<b.1)
        }
        if seen<=limit {
            var rows=[(Entry,Int)]()
            rows.reserveCapacity(seen)
            for (index,entry) in entries.enumerated() where entry.kind != .folder && entry.ext != "app" {
                rows.append((entry,index))
            }
            rows.sort(by:byDate)
            return rows.map(\.0)
        }
        let floor=heap[0]
        var above=[(Entry,Int)]()
        above.reserveCapacity(limit)
        var tied=[(Entry,Int)]()
        tied.reserveCapacity(limit)
        for (index,entry) in entries.enumerated() {
            guard entry.kind != .folder, entry.ext != "app" else {continue}
            let time=entry.modified.timeIntervalSince1970
            if time>floor {above.append((entry,index))}
            else if time==floor && tied.count<limit {tied.append((entry,index))}
        }
        above.append(contentsOf:tied.prefix(limit-above.count))
        above.sort(by:byDate)
        return above.map(\.0)
    }

    static func quick(_ query:Query,path:URL,index:[Entry],limit:Int,lookup:PathLookup?=nil) throws -> [Entry] {
        guard limit>0 else {return []}
        let names=try query.firstNames(in:index,limit:limit)
        if query.order == .best && names.rows.count==limit {return names.rows}
        let rows=(try? content(query,path:path,index:index,names:names.rows,namedPaths:names.paths,lookup:lookup)) ?? names.rows
        try Task.checkCancellation()
        return Array(rows.prefix(limit))
    }

    static func content(_ query: Query, path:URL, index:[Entry], names:[Entry],namedPaths:Set<String>?=nil,lookup:PathLookup?=nil) throws -> [Entry] {
        guard !query.exact,query.scope != .name,!query.phrase.isEmpty,
              FileManager.default.fileExists(atPath:path.path) else {return names}
        let hits = try LocalIndex(path,readOnly:true).matches(query)
        if hits.isEmpty {return names}
        var stamps = [String:Date]()
        if let lookup,index.count>=1024,index.count<=4_000_000 {
            stamps=try lookup.stamps(in:index,for:hits)
        } else {
            let candidates=Set(hits.map(\.path))
            for (i,entry) in index.enumerated() {
                if i%4096==0 {try Task.checkCancellation()}
                if candidates.contains(entry.path) {stamps[entry.path]=entry.modified}
            }
        }
        let named = namedPaths ?? Set(names.map(\.path))
        var rows=names + hits.filter{!named.contains($0.path) && stamps[$0.path]?.timeIntervalSince1970 == $0.modified.timeIntervalSince1970}
        switch query.order {
        case .best:break
        case .name:rows.sort{$0.key<$1.key}
        case .date:rows.sort{$0.modified>$1.modified}
        case .size:rows.sort{($0.bytes ?? -1)>($1.bytes ?? -1)}
        }
        return rows
    }

    private static func sameRows(_ a: [Entry], _ b: [Entry]) -> Bool {
        a.elementsEqual(b) {
            $0.path == $1.path && $0.modified == $1.modified && $0.bytes == $1.bytes &&
            $0.kind == $1.kind && $0.passage == $1.passage && $0.added == $1.added
        }
    }

    func search(preserving: Bool = false) {
        queryID += 1
        queryTask?.cancel()
        guard let path=indexURL else {return}
        let query=Query.interpret(text,kind:kind,order:order,scope:scope,exact:exact)
        let browsing=text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        let isRecent=root==Place.recent
        let countPhotos = browsing && !virtual && kind == .all
        let overview=root==Place.mac && browsing && kind == .all
        if waitingForQuery && !overview {scan()}
        let useChildren=isRecent || (browsing && (root != Place.mac || overview))
        let index=useChildren ? children:report.entries
        let lookup=useChildren ? nil:pathLookup
        let id=queryID, oldRows=matches, oldRevision=revision
        searching=true
        queryTask=Task.detached(priority:.userInitiated) { [weak self] in
            do {
                if !browsing {try await Task.sleep(nanoseconds:40_000_000)}
                var rows: [Entry]
                if browsing && query.order == .best && !isRecent {
                    rows = query.kind == .all ? index : index.filter { $0.kind == query.kind }
                    var comparisons = 0
                    try rows.sort { a,b in
                        comparisons += 1
                        if comparisons % 2048 == 0 { try Task.checkCancellation() }
                        if (a.kind == .folder) != (b.kind == .folder) {return a.kind == .folder}
                        return a.key.localizedStandardCompare(b.key) == .orderedAscending
                    }
                } else { rows = try query.results(in:index) }
                var warning:String?
                do {rows=try Self.content(query,path:path,index:index,names:rows,lookup:lookup)}
                catch {warning=error.localizedDescription}
                try Task.checkCancellation()
                let delta=preserving ? try RowRefresh.prepare(oldRows,rows,revision:oldRevision) : nil
                let unchanged=preserving && (delta?.changed.isEmpty == true || (oldRows.isEmpty && rows.isEmpty))
                var photos=IndexSet()
                if countPhotos && !unchanged {
                    for i in rows.indices {
                        if i%2048==0 {try Task.checkCancellation()}
                        if rows[i].kind == .image {photos.insert(i)}
                    }
                }
                Task { @MainActor [weak self, rows, warning] in
                    guard let self,self.queryID==id else {return}
                    if let warning {self.issue=warning}
                    if unchanged { self.searching = false; return }
                    self.photoIndexes = photos
                    self.keepSelection=preserving
                    self.rowRefresh=delta
                    self.matches=rows;self.revision+=1;self.searching=false
                }
            } catch {}
        }
    }

    func resetFilters() {
        exact = false
        scope = .both
        kind = .all
        text = ""
        focusToken += 1
    }

    func notify(_ message: String) {
        if let owner {owner.notify(message);return}
        dismissToast?.cancel()
        toast = message
        let timer = DispatchWorkItem { [weak self] in self?.toast = nil }
        dismissToast = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: timer)
    }

    enum Action { case open, reveal, copyPath, preview, scope }

    func act(_ action: Action, on entry: Entry? = nil) {
        // An immediate Return after a keystroke must never open the previous query's selection.
        if entry == nil && (searching || (showGrid ? grid?.revision : table?.revision) != revision) {
            notify("Espera a que termine la búsqueda")
            return
        }
        guard let item = entry ?? (showGrid ? selection.first:table?.current) else { return }
        let url = item.url
        switch action {
        case .open:
            if item.kind == .folder {navigate(url);return}
            if item.passage?.page ?? 0 > 0 {preview?(item);return}
            if !NSWorkspace.shared.open(url) { notify("No se pudo abrir el elemento") }
        case .reveal:
            NSWorkspace.shared.activateFileViewerSelecting([url])
        case .copyPath:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.path, forType: .string)
            notify("Ruta copiada")
        case .preview: preview?(item)
        case .scope:
            if item.kind == .folder {
                navigate(url)
            }
        }
    }

    func showIssue() {
        guard let issue else { return }
        let alert = NSAlert()
        alert.messageText = "Resultados incompletos"
        alert.informativeText = issue
        alert.addButton(withTitle: "Aceptar")
        alert.addButton(withTitle: "Elegir otra carpeta")
        if alert.runModal() == .alertSecondButtonReturn { pick() }
    }
}
