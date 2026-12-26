import SwiftUI
import Quartz

enum Accent:String, Codable, CaseIterable {
    case blue="Azul", ocean="Océano", mint="Verde", amber="Ámbar", coral="Coral", pink="Rosa", violet="Violeta", graphite="Grafito", system="Mac", custom="Personalizado"
    static var current = Accent.blue
    static var customRGB=0x1B77CF
    static func select(_ options:LayoutOptions) {
        current=options.accent
        customRGB=options.customRGB
    }
    static func color(_ rgb:Int)->NSColor {
        NSColor(srgbRed:CGFloat((rgb>>16)&255)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
    }
    var color:NSColor {
        switch self {
        case .blue:return .originalBlue
        case .system:return .controlAccentColor
        case .custom:
            let rgb=Self.customRGB
            return NSColor(name:nil) { appearance in
                let base=Self.color(rgb)
                let light=base.redComponent*0.21+base.greenComponent*0.72+base.blueComponent*0.07
                let dark=appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
                if dark && light<0.6 {return base.blended(withFraction:(0.6-light)/(1-light),of:.white) ?? base}
                if !dark && light>0.46 {return base.blended(withFraction:1-0.46/light,of:.black) ?? base}
                return base
            }
        default:
            let rgb:(CGFloat,CGFloat,CGFloat)
            switch self {
            case .ocean:rgb=(0,0.43,0.51)
            case .mint:rgb=(0.04,0.45,0.27)
            case .amber:rgb=(0.67,0.37,0)
            case .coral:rgb=(0.78,0.22,0.14)
            case .pink:rgb=(0.76,0.12,0.39)
            case .violet:rgb=(0.43,0.23,0.78)
            default:rgb=(0.32,0.36,0.43)
            }
            return NSColor(name:nil) { appearance in
                let base=NSColor(srgbRed:rgb.0,green:rgb.1,blue:rgb.2,alpha:1)
                return appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
                    ? base.blended(withFraction:0.48,of:.white) ?? base : base
            }
        }
    }
}

struct LayoutOptions:Codable,Equatable {
    var accent = Accent.blue
    var customRGB=0x1B77CF
    var favoriteOrder=[String]()
    var hiddenFavorites=Set<String>()
    var appearance = 0
    var sidebar = true
    var filters = true
    var status = true
    var preview = false
    var previewWidth = 265.0
    var stacked = false
    var searchOnTop = true
    var compact = false
    var showDates = true
    var showSizes = true
    var tileWidth = 118.0
    var wash = 0.06
    var spring = true
    var delay = 0.6
    var learn = true
    var desktop = false
    var hiddenTools = Set<String>()
    var scheme:ColorScheme? {appearance == 1 ? .light : (appearance == 2 ? .dark : nil)}
}

enum WorkspaceAction:String {
    case settings="Personalizar Lupa", move="Mover a una carpeta", group="Nueva carpeta con la selección"
    case flatten="Extraer archivos de subcarpetas", rename="Renombrar en lote", decorate="Personalizar carpetas"
    case smart="Organización inteligente", topics="Mis temas"
}
struct WorkspaceRequest:Identifiable {
    let id=UUID()
    let action:WorkspaceAction
    let items:[Entry]
    let base:URL?
}

extension Model {
    var workspace:Model {owner ?? self}
    var orderedFavorites:[Place] {
        let custom=favorites.map { path->Place in
            let url=URL(fileURLWithPath:path,isDirectory:true)
            return Place(name:Place.title(url),icon:"folder",url:url)
        }
        let all=finderPlaces + custom + Place.standardFavorites + [Place.personal[0]]
        var seen=Set<String>()
        let unique=all.filter{!Place.hiddenInSidebar($0.url) && seen.insert($0.id).inserted}
        guard !style.favoriteOrder.isEmpty else {return unique}
        let pinned=style.favoriteOrder.compactMap{key in unique.first{$0.id==key}}
        return pinned+unique.filter{!style.favoriteOrder.contains($0.id)}
    }
    func shiftFavorite(_ id:String,_ direction:Int) {
        var order=orderedFavorites.map(\.id)
        guard let index=order.firstIndex(of:id),order.indices.contains(index+direction) else {return}
        order.swapAt(index,index+direction)
        style.favoriteOrder=order
    }
    var activePane:Model {
        guard section == .files,let focusedPane else {return self}
        return peers.first{ObjectIdentifier($0)==focusedPane} ?? self
    }
    var paneNumber:Int { (workspace.panes.firstIndex{$0 === self} ?? 0)+1 }
    func activatePane() {
        let key=owner == nil ? nil:ObjectIdentifier(self)
        if workspace.focusedPane != key {workspace.focusedPane=key}
    }
    func refreshPanes(moved:[OperationRecord]=[]) {
        // A transfer in the other pane should not start a global scan.
        if root != Place.mac || !text.isEmpty || !visibleIndex.isEmpty {scan(afterTransfer:true,moved:moved)}
        peers.forEach{$0.scan(afterTransfer:true)}
        if style.desktop { refreshDesktop() }
    }
    func extractHere() {
        guard let root,root.isFileURL,!directOnly,root.path != Place.home.path,root.path != Place.applications.path else {
            notify("Entra primero en una carpeta de trabajo")
            return
        }
        present(.flatten,items:[Entry(path:root.path,folder:true)])
    }
    func presentSelection(_ action:WorkspaceAction) {
        guard workspace.section == .files,!selection.isEmpty,!searching else {workspace.notify("Selecciona primero los archivos");return}
        present(action,items:selection)
    }
    func present(_ action:WorkspaceAction,items:[Entry]=[]) {
        guard workspace.sheet == nil,!workspace.transferring else {return}
        workspace.sheet = WorkspaceRequest(action:action,items:items,base:action == .smart ? workspace.activePane.root:root)
    }
    func sortMenu() -> NSMenu {
        let menu = NSMenu(title:"Ordenar por")
        for option in Order.criteria {
            let item = MenuAction(title:option.title(searching:!text.isEmpty),action:nil,keyEquivalent:"")
            item.execute = { [weak self] in if self?.order.criterion != option { self?.order = option } }
            item.target = item
            item.action = #selector(MenuAction.run)
            item.state = order.criterion == option ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    func appendActions(_ menu:NSMenu) {
        let items=selection
        let sort = menu.addItem(withTitle:"Ordenar por",action:nil,keyEquivalent:"")
        sort.image = NSImage(systemSymbolName:"arrow.up.arrow.down",accessibilityDescription:nil)
        sort.submenu = sortMenu()
        guard !items.isEmpty else {return}
        func add(_ name:String,_ symbol:String,_ run:@escaping()->Void) {
            let item=MenuAction(title:name,action:nil,keyEquivalent:"")
            item.execute=run
            item.target=item
            item.action = #selector(MenuAction.run)
            item.image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
            menu.addItem(item)
        }
        func request(_ action:WorkspaceAction,_ icon:String) {
            add(action.rawValue+"…",icon) { [weak self] in self?.present(action,items:items) }
        }
        menu.addItem(.separator())
        if items.count == 1 && items[0].kind == .folder && workspace.peers.count<3 {
            add("Abrir en un panel nuevo","rectangle.split.2x1") { [weak self] in self?.workspace.addPane(at:items[0].url) }
        }
        for peer in workspace.panes where peer !== self {
            guard let destination=peer.root,destination.isFileURL else {continue}
            add("Mover al panel \(peer.paneNumber) · "+Place.title(destination),"arrow.left.arrow.right") { [weak self] in
                self?.transfer(items.map(\.url),to:destination,move:true)
            }
        }
        if Set(items.map(\.parent)).count == 1 {request(.group,"folder.badge.plus")}
        request(.rename,"textformat.abc")
        if items.allSatisfy({$0.kind == .folder}) {
            if items.count==1 {request(.flatten,"arrow.up.doc")}
            request(.decorate,"paintpalette")
        }
        menu.addItem(.separator())
    }
}

private final class MenuAction:NSMenuItem {
    var execute:(()->Void)?
    @objc func run() {execute?()}
}

struct PaneHeader:View {
    @ObservedObject var model:Model
    @ObservedObject var owner:Model
    var body:some View {
        let active=owner.activePane === model
        HStack(spacing:6) {
            Text(String(model.paneNumber)).font(.caption.bold()).frame(width:17,height:17)
                .background(Color.secondary.opacity(0.13),in:Circle())
            Button {model.activatePane();model.goBack()} label:{Image(systemName:"chevron.left")}.disabled(model.back.isEmpty)
            Button {model.activatePane();model.up()} label:{Image(systemName:"arrow.up")}.disabled(model.virtual)
            if let root=model.root {
                Menu {
                    Button("Elegir carpeta…"){model.activatePane();model.pick()}
                    Divider()
                    ForEach(owner.locations.filter{$0.url.isFileURL}) { place in
                        Button(place.name){model.activatePane();model.navigate(place.url)}
                    }
                    ForEach(owner.favorites,id:\.self) { path in
                        Button((path as NSString).lastPathComponent){model.activatePane();model.navigate(URL(fileURLWithPath:path,isDirectory:true))}
                    }
                } label:{Label(Place.title(root),systemImage:"folder").lineLimit(1)}
                .menuStyle(.borderlessButton).help(root.path)
            }
            Spacer(minLength:0)
            Button {model.activatePane();model.showGrid.toggle()} label:{Image(systemName:model.showGrid ? "list.bullet":"square.grid.2x2")}
            if model.owner != nil {
                Button {owner.closePane(model)} label:{Image(systemName:"xmark")}.help("Cerrar este panel")
            }
        }.buttonStyle(.plain).padding(.horizontal,12).frame(height:34)
        .foregroundStyle(active ? Color.lupa:Color.secondary)
        .background((active ? Color.lupa:Color.secondary).opacity(0.09))
        .contentShape(Rectangle()).onTapGesture {model.activatePane()}
    }
}
struct SecondaryPane:View {
    @ObservedObject var model:Model
    @ObservedObject var owner:Model
    var body:some View {
        VStack(spacing:0) {
            PaneHeader(model:model,owner:owner)
            ZStack {
                if model.showGrid {FilesGrid(model:model)} else {ResultList(model:model)}
                if model.matches.isEmpty {
                    Text(model.issue ?? (model.busy ? "Leyendo…" : "Arrastra archivos aquí"))
                        .foregroundStyle(.secondary).allowsHitTesting(false)
                }
            }
        }
    }
}

struct SecondaryStatus:View {
    @ObservedObject var model:Model
    @ObservedObject var info:SelectionInfo
    var body:some View {
        Text("Panel \(model.paneNumber) · \(info.count) de \(model.matches.count)").foregroundStyle(.secondary)
        Button("Seleccionar todo"){model.selectAllResults()}
        Button("Mover a…"){model.presentSelection(.move)}.disabled(info.count==0)
    }
}

struct Inspector:View {
    @ObservedObject var model:Model
    @ObservedObject var info:SelectionInfo
    @ViewState private var displayed:Entry?
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("Vista previa").font(.headline)
                Spacer()
                Button {model.workspace.style.preview=false} label:{ Image(systemName:"xmark") }.buttonStyle(.plain)
            }
            if let item=info.item {
                if item.kind == .folder {
                    ResultIcon(entry:item,hidden:model.hidden).frame(maxWidth:.infinity,maxHeight:.infinity)
                } else if let displayed,displayed.path == item.path {
                    InlinePreview(url:item.url).frame(maxWidth:.infinity,maxHeight:.infinity)
                        .clipShape(RoundedRectangle(cornerRadius:9))
                } else { Spacer() }
                Text(item.name).fontWeight(.semibold).lineLimit(2).truncationMode(.middle)
                Text(item.parent).font(.caption).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                if let size = item.bytes {Text(ByteCountFormatter.string(fromByteCount:Int64(size),countStyle:.file)).font(.caption)}
                HStack {
                    Button("Abrir"){model.act(.open,on:item)}
                    Button("Información"){model.information?(item)}
                }
            } else {
                Spacer()
                Text(info.count>1 ? "\(info.count) elementos seleccionados":"Selecciona un archivo")
                    .foregroundStyle(.secondary).frame(maxWidth:.infinity)
                Spacer()
            }
        }.padding(14).background(Color.lupa.opacity(0.025))
        .task(id:info.item?.path) {
            guard info.item?.kind != .folder else {displayed=nil;return}
            try? await Task.sleep(nanoseconds:140_000_000)
            if !Task.isCancelled {displayed=info.item}
        }
    }
}
private struct InlinePreview:NSViewRepresentable {
    let url:URL
    func makeNSView(context:Context)->QLPreviewView {QLPreviewView(frame:.zero,style:.compact)!}
    func updateNSView(_ view:QLPreviewView,context:Context) {
        if (view.previewItem as? NSURL)?.path != url.path {view.previewItem=url as NSURL}
    }
    static func dismantleNSView(_ view:QLPreviewView,coordinator:()){view.previewItem=nil;view.close()}
    func sizeThatFits(_ proposal:ProposedViewSize,nsView:QLPreviewView,context:Context)->CGSize? {
        proposal.replacingUnspecifiedDimensions(by:CGSize(width:210,height:240))
    }
}


// Select the property wrapper even on SDKs that also declare an opt-in
// State macro. The command-line toolchain does not ship SwiftUIMacros.
typealias ViewState<Value> = SwiftUI.State<Value>
