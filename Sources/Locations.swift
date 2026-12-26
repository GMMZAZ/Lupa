import AppKit
import CoreServices

// Virtual locations never double as file system destinations.
extension Place {
    static let mac = URL(string:"lupa-location://search/mac")!
    static let recent = URL(string:"lupa-location://search/recent")!
    static let shared = URL(string:"lupa-location://search/shared")!
    static let applications = URL(fileURLWithPath:"/Applications",isDirectory:true)
    static let systemApps = URL(fileURLWithPath:"/System/Applications",isDirectory:true)
    static let cloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs",isDirectory:true)
    static let allMac = Place(name:"Todo el Mac",icon:"desktopcomputer",url:mac)
    static let recents = Place(name:"Recientes",icon:"clock",url:recent)
    static let sharedItems = Place(name:"Compartido",icon:"person.2",url:shared)
    static let drive = Place(name:"iCloud Drive",icon:"icloud",url:cloud)
    static let apps = Place(name:"Aplicaciones",icon:"square.grid.2x2",url:applications)
    static let personal = [
        Place(name:"Imágenes",icon:"photo",url:home.appendingPathComponent("Pictures")),
        Place(name:"Música",icon:"music.note",url:home.appendingPathComponent("Music")),
        Place(name:"Películas",icon:"film",url:home.appendingPathComponent("Movies"))
    ]
    static let standardFavorites = [apps,shortcuts[2],shortcuts[1],shortcuts[0]]
    static let known = [allMac,recents,sharedItems,drive,apps] + shortcuts + personal

    static func hiddenInSidebar(_ url:URL)->Bool {
        [home,cloud,shared,personal[1].url,personal[2].url].contains{$0.path==url.path} || url.path=="/"
    }
    static func volume(_ url:URL) -> Place {
        let v=try? url.resourceValues(forKeys:[.volumeLocalizedNameKey,.volumeIsInternalKey,.volumeIsLocalKey])
        let name=v?.volumeLocalizedName ?? FileManager.default.displayName(atPath:url.path)
        let icon=v?.volumeIsLocal==false ? "network" : (v?.volumeIsInternal==false ? "externaldrive":"internaldrive")
        return Place(name:name,icon:icon,url:url)
    }
    static func volumes() -> [Place] {
        let mounts=FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:[.volumeLocalizedNameKey],options:.skipHiddenVolumes) ?? []
        return ([URL(fileURLWithPath:"/",isDirectory:true)] + mounts.filter{$0.path.hasPrefix("/Volumes/")}).map(volume)
    }
    static func providers() -> [Place] {
        let folder=home.appendingPathComponent("Library/CloudStorage")
        let children=(try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.isDirectoryKey],options:.skipsHiddenFiles)) ?? []
        return children.filter{(try? $0.resourceValues(forKeys:[.isDirectoryKey]).isDirectory)==true}.map{
            Place(name:FileManager.default.displayName(atPath:$0.path),icon:"cloud",url:$0)
        }
    }
    static func finderFavorites() -> [Place] {
        // Read a snapshot only. Do not mount offline aliases or ask for credentials.
        guard let list=LSSharedFileListCreate(nil,kLSSharedFileListFavoriteItems.takeUnretainedValue(),nil)?.takeRetainedValue(),
              let items=LSSharedFileListCopySnapshot(list,nil)?.takeRetainedValue() as? [LSSharedFileListItem] else {return standardFavorites}
        var paths=Set<String>()
        let places=items.compactMap { item -> Place? in
            guard let url=LSSharedFileListItemCopyResolvedURL(item,3,nil)?.takeRetainedValue() as URL?,
                  url.isFileURL,paths.insert(url.path).inserted,url.path != cloud.path,
                  !url.path.hasPrefix("/System/Library/CoreServices/Finder.app/"),
                  url.hasDirectoryPath || (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory)==true else {return nil}
            if let standard=known.first(where:{$0.url.path==url.path}) {return standard}
            return Place(name:FileManager.default.displayName(atPath:url.path),icon:"folder",url:url)
        }
        return places.isEmpty ? standardFavorites:places
    }
    static func builtIn(_ url:URL) -> String? {
        known.first{$0.url.path==url.path && $0.url.scheme==url.scheme}?.name
    }
}

extension Model {
    var virtual:Bool {root?.isFileURL==false}
    var global:Bool {root==Place.mac || root==Place.recent}
    var locations:[Place] {
        var seen=Set<String>()
        return ([Place.allMac,Place.recents] + finderPlaces + Place.standardFavorites + [Place.shortcuts[3]] + Place.personal + [Place.drive,Place.sharedItems] + providers + volumes)
            .filter{!Place.hiddenInSidebar($0.url) && seen.insert($0.url.absoluteString).inserted}
    }
    var globalSources:[URL] {
        if let customRoots {return customRoots}
        var urls=[Place.home,Place.applications,Place.systemApps,URL(fileURLWithPath:"/Users/Shared",isDirectory:true)]
        if FileManager.default.fileExists(atPath:Place.cloud.path) {urls.append(Place.cloud)}
        urls += providers.map(\.url)
        urls += extraSources.map{URL(fileURLWithPath:$0,isDirectory:true)}
        var seen=Set<String>()
        return urls.filter{seen.insert($0.path).inserted && !excluded.contains($0.path)}
    }
    var scanRoots:[URL] {
        guard let root else {return []}
        if global {return globalSources}
        if root == Place.shared {return [Place.cloud]}
        if root.path == Place.applications.path {return [Place.applications,Place.systemApps]}
        return [root]
    }
    func updateLocations() {
        let old=volumes.map(\.id)+providers.map(\.id)
        volumes=Place.volumes()
        providers=Place.providers()
        if global,let root,old != volumes.map(\.id)+providers.map(\.id) {choose(root)}
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let places=Place.finderFavorites()
            DispatchQueue.main.async { [weak self] in self?.finderPlaces=places }
        }
    }
    func openSystemPlace(_ app:String) {
        let url=URL(fileURLWithPath:"/System/Library/CoreServices/Finder.app/Contents/Applications/\(app).app")
        if !NSWorkspace.shared.open(url) {notify("No se pudo abrir "+app)}
    }
    func showLocation(_ url:URL) {
        if url==Place.mac && !text.isEmpty && section == .files {
            changeSearchLocation(url)
        } else {navigate(url)}
    }
    func changeSearchLocation(_ url:URL) {
        guard root != url else {return}
        if let root {back.append(root);forward=[]}
        choose(url)
    }
    func up() {
        guard let root,root.isFileURL,root.path != "/" else {return}
        if root.path==Place.cloud.path || root.path==Place.home.path ||
            volumes.contains(where:{$0.url.path==root.path}) || providers.contains(where:{$0.url.path==root.path}) {
            navigate(Place.mac)
        } else {navigate(root.deletingLastPathComponent())}
    }
    func editSources(add:Bool,path:String?=nil) {
        if add {
            let picker=NSOpenPanel()
            picker.canChooseFiles=false
            picker.canChooseDirectories=true
            picker.prompt="Incluir en Todo el Mac"
            guard picker.runModal() == .OK,let url=picker.url?.resolvingSymlinksInPath() else {return}
            guard !["/","/System","/Library","/private","/Volumes","/Users","/System/Volumes/Data"].contains(url.path) else {
                notify("Selecciona una carpeta de archivos o un disco externo")
                return
            }
            if excluded.contains(where:{url.path==$0 || url.path.hasPrefix($0+"/")}) {
                notify("Quita primero la exclusión desde el menú de opciones")
                return
            }
            if !globalSources.contains(where:{$0.path==url.path}) {extraSources.append(url.path)}
        } else if let path {extraSources.removeAll{$0==path}}
        defaults?.set(extraSources,forKey:"extraSources")
        if global, let root {choose(root)}
    }
}

extension Scanner {
    static func combined(_ roots:[URL],hidden:Bool,excluded:[String],sharedOnly:Bool=false,
                         progress:(ScanReport)->Void = {_ in}) throws -> ScanReport {
        var merged=ScanReport()
        var seen=Set<String>()
        let cache=LocalIndex.directory.path
        let ignore=excluded+[cache]
        for (number,root) in roots.enumerated() {
            try Task.checkCancellation()
            if ignore.contains(where:{root.path==$0 || root.path.hasPrefix($0+"/")}) {continue}
            let isApps=root.path==Place.applications.path || root.path==Place.systemApps.path
            let part=try scan(root,hidden:hidden,direct:isApps,excluded:ignore) { current in
                guard !sharedOnly else {return}
                if number == 0 {progress(current)}
                else {
                    var partial=merged
                    partial.entries.append(contentsOf:current.entries.filter{!seen.contains($0.path)})
                    progress(partial)
                }
            }
            if !sharedOnly && roots.count==1 {return part}
            if merged.firstError==nil {merged.firstError=part.firstError}
            merged.failures+=part.failures
            for item in part.entries where seen.insert(item.path).inserted {
                if sharedOnly {
                    try Task.checkCancellation()
                    guard (try? item.url.resourceValues(forKeys:[.ubiquitousItemIsSharedKey]).ubiquitousItemIsShared)==true else {continue}
                }
                merged.entries.append(item)
            }
            progress(merged)
        }
        return merged
    }
}

extension Scanner {
    // Only the Applications browser is flattened. Duplicate review and file
    // operations still use real paths, including the protected system originals.
    static func applicationBrowser(hidden: Bool, excluded: [String]) throws -> ScanReport {
        let roots = [Place.applications, Place.systemApps]
        var report = try combined(roots, hidden: hidden, excluded: excluded)
        let folders = roots.map { $0.appendingPathComponent("Utilities", isDirectory: true) }
        let visible = Set(report.entries.filter { $0.kind == .folder }.map(\.path))
        report.entries.removeAll { item in
            item.kind == .folder && folders.contains { $0.path == item.path }
        }
        var shown = Set(report.entries.filter { $0.ext == "app" }.map(\.key))
        for folder in folders where visible.contains(folder.path) {
            let contents = try scan(folder, hidden: hidden, direct: true, excluded: excluded)
            report.failures += contents.failures
            report.firstError = report.firstError ?? contents.firstError
            for entry in contents.entries where entry.name != ".localized" {
                if entry.ext == "app" && !shown.insert(entry.key).inserted { continue }
                report.entries.append(entry)
            }
        }
        return report
    }
}
