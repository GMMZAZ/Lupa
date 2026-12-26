import SwiftUI

extension NSColor {
    static var lupaBlue: NSColor { Accent.current.color }
    static let originalBlue = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.39, green: 0.75, blue: 1, alpha: 1)
            : NSColor(srgbRed: 0.025, green: 0.35, blue: 0.76, alpha: 1)
    }
}
extension Color {
    static var lupa: Color { Color(nsColor: .lupaBlue) }
}

struct FlatButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(.primary.opacity(configuration.isPressed ? 0.13 : 0),
                        in: RoundedRectangle(cornerRadius: 7))
    }
}

struct Key: View {
    let value: String
    init(_ value: String) { self.value = value }
    var body: some View {
        Text(value)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .padding(.horizontal, 5).frame(height: 19)
            .background(.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 4))
    }
}

struct MainView: View {
    @ObservedObject var model: Model
    @FocusState private var typing: Bool
    @Environment(\.colorScheme) var theme
    private var filtered: Bool { model.kind != .all || !model.text.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            title
            if let root = model.root {
                Divider()
                GeometryReader { geo in
                let limit=max(160,min(430,geo.size.width-645))
                HStack(spacing:0) {
                    if model.style.sidebar {
                        Sidebar(model:model,root:root)
                            .frame(width:min(limit,model.sidebarWidth))
                        SidebarDivider(model:model,limit:limit).frame(width:9)
                    }
                    VStack(spacing:0) {
                        if model.section == .files {
                            if model.tabs.count > 1 {TabStrip(model:model)}
                            if model.style.searchOnTop {searchBar}
                            if model.style.filters || filtered {filters(root)}
                            Divider()
                            HStack(spacing:0) {
                                panes
                                if model.style.preview {
                                    Divider()
                                    Inspector(model:model.activePane,info:model.activePane.selectionInfo)
                                        .frame(width:min(CGFloat(model.style.previewWidth),geo.size.width*0.3))
                                }
                            }
                            if !model.style.searchOnTop {searchBar.padding(.bottom,10)}
                        } else if model.section == .subjects { StudyReview(model:model) }
                        else { Review(model:model,root:root) }
                        if model.style.status || model.transferring || model.toast != nil || model.issue != nil {
                            Divider()
                            ResultStatus(model: model, info: model.selectionInfo)
                        }
                    }.frame(maxWidth:.infinity)
                }
                }
            } else {
                Welcome(model: model)
            }
        }
        .background {
            ZStack {
                Color(nsColor: .textBackgroundColor)
                LinearGradient(colors: [Color.lupa.opacity(model.style.wash * (theme == .dark ? 1.5 : 1)), .clear],
                               startPoint: .top, endPoint: .init(x: 0.5, y: 0.4))
            }
        }
        .ignoresSafeArea()
        .onChange(of: model.focusToken) { _, _ in focus() }
        .onChange(of: model.resumeTyping) { _, _ in
            typing = true
            DispatchQueue.main.async {
                if let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor {
                    editor.setSelectedRange(NSRange(location: (model.text as NSString).length, length: 0))
                }
            }
        }
        .onAppear { focus() }
        .frame(minWidth: 920, minHeight: 520)
        .tint(.lupa)
        .preferredColorScheme(model.style.scheme)
        .sheet(item:$model.sheet) { request in
            WorkspaceSheet(model:model,request:request)
                .tint(.lupa).preferredColorScheme(model.style.scheme)
        }
    }

    private func companion(_ peer:Model)->some View {
        SecondaryPane(model:peer,owner:model).id(ObjectIdentifier(peer))
            .frame(minWidth:180,maxWidth:.infinity,minHeight:115,maxHeight:.infinity)
    }

    @ViewBuilder private var panes: some View {
        let peers=model.peers
        if peers.count==3 {
            VSplitView {
                HSplitView {primaryPane;companion(peers[0])}
                HSplitView {companion(peers[1]);companion(peers[2])}
            }
        } else if peers.count==2 {
            if model.style.stacked {
                VSplitView {
                    primaryPane
                    HSplitView {companion(peers[0]);companion(peers[1])}
                }
            } else {
                HSplitView {
                    primaryPane
                    VSplitView {companion(peers[0]);companion(peers[1])}
                }
            }
        } else if let other=peers.first {
            if model.style.stacked {
                VSplitView {primaryPane;companion(other)}
            } else {
                HSplitView {primaryPane;companion(other)}
            }
        } else {results}
    }

    private var panelMenu:some View {
        let count=model.panes.count
        return Menu {
            ForEach(1...4,id:\.self) { number in
                Button {
                    model.setPaneCount(number)
                } label:{
                    Label(number==1 ? "Un panel":"\(number) paneles",systemImage:number==count ? "checkmark":"rectangle")
                }
            }
            Divider()
            Toggle("Panel principal arriba",isOn:$model.style.stacked).disabled(count==4)
        } label:{
            let icon=count==4 ? "square.grid.2x2" : (count==3 ? "rectangle.split.3x1":(model.style.stacked ? "rectangle.split.1x2":"rectangle.split.2x1"))
            Image(systemName:icon).foregroundStyle(count==1 ? Color.secondary:Color.lupa).frame(width:24,height:26)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
         .help("Elegir entre uno y cuatro paneles")
    }

    private var primaryPane: some View {
        VStack(spacing:0) {
            PaneHeader(model:model,owner:model)
            results
        }.frame(minWidth:180,maxWidth:.infinity,minHeight:115,maxHeight:.infinity)
    }

    private func focus() {
        guard model.root != nil else { return }
        DispatchQueue.main.async {
            typing = true
            DispatchQueue.main.async {
                if let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor {
                    editor.selectAll(nil)
                }
            }
        }
    }

    private var title: some View {
        ZStack {
            if let root=model.root {
                Text(Place.title(root)).font(.system(size:13,weight:.semibold)).lineLimit(1).truncationMode(.middle).frame(maxWidth:145).offset(x:-55)
            } else {Text("Lupa").font(.headline)}
            HStack(spacing:8) {
                if let root=model.root {
                    Button {model.activePane.goBack()} label:{Image(systemName:"chevron.left").frame(width:22,height:26)}.disabled(model.activePane.back.isEmpty).help("Atrás")
                    Button {model.activePane.goForward()} label:{Image(systemName:"chevron.right").frame(width:22,height:26)}.disabled(model.activePane.forward.isEmpty).help("Adelante")
                    Button {model.activePane.up()} label:{Image(systemName:"arrow.up").frame(width:22,height:26)}.disabled(model.activePane.virtual || model.activePane.root?.path=="/").help("Carpeta superior")
                    Button {model.newTab(model.activePane.root ?? root)} label:{Image(systemName:"plus").frame(width:22,height:26)}.help("Nueva pestaña (⌘T)")
                }
                Spacer()
                if model.root != nil {
                    Button {model.style.sidebar.toggle()} label:{Image(systemName:"sidebar.left").frame(width:23,height:26)}.help("Mostrar u ocultar barra lateral")
                    panelMenu
                    Button {model.style.preview.toggle()} label:{Image(systemName:"sidebar.right").foregroundStyle(model.style.preview ? Color.lupa : .secondary).frame(width:23,height:26)}.help("Vista previa lateral (⇧⌘P)")
                    Button {model.present(.settings)} label:{Image(systemName:"slider.horizontal.3").frame(width:23,height:26)}.help("Personalizar Lupa (⌘,)")
                    Button {model.toggleHUD?()} label:{Image(systemName:"command").frame(width:23,height:26)}.help("Abrir Lupa rápida (⌥Espacio)")
                    Divider().frame(height:16)
                    if let root=model.root,root.isFileURL {
                        let star=model.favorites.contains(root.path)
                        let fixed=model.finderPlaces.contains{$0.url.path==root.path}
                        Button {model.toggleFavorite(root)} label:{
                            Image(systemName:(star || fixed) ? "star.fill":"star").frame(width:23,height:26)
                        }.disabled(fixed).help(fixed ? "Favorito de Finder" : (star ? "Quitar de favoritos":"Añadir a favoritos"))
                    }
                    Button {model.activePane.nameDialog()} label:{Image(systemName:"folder.badge.plus").frame(width:25,height:26)}.help("Nueva carpeta").disabled(model.activePane.virtual)
                    Button {model.activePane.showGrid.toggle();model.defaults?.set(model.showGrid,forKey:"grid")} label:{
                        Image(systemName:model.activePane.showGrid ? "list.bullet":"square.grid.2x2").frame(width:25,height:26)
                    }.help("Alternar lista y cuadrícula")
                    Button { model.activePane.scan();if model.section == .subjects {model.refreshStudyInbox(force:true)} else if model.section != .files {model.runReview(model.section)} } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 25, height: 26)
                    }.help("Actualizar (⌘R)")
                }
                Menu {
                    Button("Personalizar Lupa…") { model.present(.settings) }
                    Button("Organización inteligente…") { model.present(.smart) }
                    if let root=model.activePane.root,root.isFileURL {
                        Button("Extraer archivos de subcarpetas aquí…") { model.activePane.extractHere() }
                        Button("Personalizar esta carpeta…") {
                            model.present(.decorate,items:[Entry(path:root.path,folder:true)])
                        }
                    }
                    Divider()
                    Button { model.pick() } label: { Label("Elegir carpeta…", systemImage: "folder") }
                    Button("Todo el Mac") {model.showLocation(Place.mac)}
                    Button("Incluir carpeta o disco en Todo el Mac…") {model.editSources(add:true)}
                    if !model.extraSources.isEmpty {
                        Menu("Quitar ubicación adicional") {
                            ForEach(model.extraSources,id:\.self){path in
                                Button(path){model.editSources(add:false,path:path)}
                            }
                        }
                    }
                    if model.root != nil {
                        Button("Olvidar carpeta y volver al inicio") { model.forget() }
                    }
                    Divider()
                    Toggle("Incluir archivos ocultos", isOn: Binding(get: { model.hidden }, set: { _ in model.showHidden() }))
                    Toggle("Reconocer texto de imágenes y escaneos",isOn:Binding(get:{model.ocr},set:{value in
                        model.ocr=value
                        model.defaults?.set(value,forKey:"ocr")
                        if let root=model.root {model.choose(root)}
                    }))
                    Button("Excluir una carpeta…") {model.excludeFolder()}
                    if !model.excluded.isEmpty {
                        Menu("Volver a incluir") {
                            ForEach(model.excluded,id:\.self) { path in
                                Button(path) {model.excluded.removeAll{$0==path};model.defaults?.set(model.excluded,forKey:"excluded");model.scan()}
                            }
                        }
                    }
                    Button("Borrar el índice local…") {
                        if model.confirmed("¿Borrar todos los índices?","Se eliminará la caché local de búsquedas. Tus archivos se conservarán.","Borrar índice") {model.clearIndex()}
                    }
                    Divider()
                    Toggle("Atajo global ⌥Espacio", isOn: Binding(get: { model.hotKey }, set: { _ in model.toggleHotKey?() }))
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 28, height: 26)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Opciones")
            }.buttonStyle(FlatButton()).foregroundStyle(.secondary).padding(.trailing,15).padding(.leading,84)
        }.frame(height: 46)
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .medium))
                .foregroundStyle(Color.lupa)
            TextField(model.virtual ? "Buscar en "+Place.title(model.root!)+"…" : "Buscar en esta carpeta y subcarpetas…", text: $model.text)
                .textFieldStyle(.plain)
                .font(.system(size: 19))
                .focused($typing)
                .onChange(of:typing) { _, value in if value { model.activatePane() } }
                .accessibilityLabel("Buscar por nombre o contenido")
                .onSubmit { model.act(.open) }
            if !model.text.isEmpty {
                Button {
                    model.text = ""
                    typing = true
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundStyle(.secondary)
                }.buttonStyle(.plain).help("Borrar búsqueda (Esc)")
            }
            Menu {
                Picker("Buscar en", selection:$model.scope) {
                    ForEach(Scope.allCases,id:\.self) {Text($0.rawValue).tag($0)}
                }.pickerStyle(.inline)
            } label:{
                HStack(spacing:5) {
                    Text(model.scope == .both ? "Nombre y texto":model.scope.rawValue)
                    Image(systemName:"chevron.down").font(.caption2)
                }.foregroundStyle(Color.lupa).font(.callout)
            }.fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden).disabled(model.exact)
            Button { model.exact.toggle() } label: {
                Label("Exacto", systemImage: "equal.square")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 10).frame(height: 28)
                    .foregroundStyle(model.exact ? Color.lupa : .secondary)
                    .background((model.exact ? Color.lupa : Color.secondary).opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 7))
            }.buttonStyle(FlatButton()).help("Coincidir con el nombre completo, incluida la extensión")
        }.padding(.horizontal,14).frame(height:48)
            .background(.secondary.opacity(0.065),in:RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).stroke(typing ? Color.lupa.opacity(0.45):Color.secondary.opacity(0.13)))
            .padding(.horizontal,18).padding(.top,14)
    }

    private func filters(_ root: URL) -> some View {
        HStack(spacing: 4) {
            if !model.text.isEmpty && (root != Place.mac || model.lastFolder != nil) {
                let folder = root==Place.mac ? (model.lastFolder ?? Place.home) : root
                HStack(spacing:1) {
                    Button {model.changeSearchLocation(Place.mac)} label:{
                        chip("Todo el Mac",selected:root==Place.mac)
                    }
                    Button {model.changeSearchLocation(folder)} label:{
                        chip(Place.title(folder),selected:root != Place.mac)
                    }.frame(maxWidth:112)
                }.buttonStyle(FlatButton())
            } else {
                Menu {
                    ForEach(model.locations) { place in
                        Button {model.showLocation(place.url)} label:{Label(place.name,systemImage:place.icon)}
                    }
                    Divider()

                    if root.isFileURL {Button("Mostrar carpeta en Finder") { NSWorkspace.shared.open(root) }}
                } label: {
                    HStack(spacing:6){
                        Image(systemName:model.virtual ? "magnifyingglass":"folder.fill").foregroundStyle(Color.lupa)
                        Text(Place.title(root)).lineLimit(1).truncationMode(.middle)
                        Image(systemName:"chevron.down").font(.caption2).foregroundStyle(.secondary)
                    }.font(.system(size:13,weight:.medium))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(maxWidth:148,alignment:.leading)
            }
            Divider().frame(height: 17).padding(.horizontal, 8)
            ForEach([Kind.all, .folder, .document, .image], id: \.self) { kind in
                Button { model.kind = kind } label: {
                    chip(kind.rawValue, selected: kind == model.kind)
                }.buttonStyle(FlatButton())
            }
            let more = Array(Kind.allCases.dropFirst(4))
            let active = more.contains(model.kind)
            Menu {
                ForEach(more, id: \.self) { kind in
                    Button { model.kind = kind } label: { Label(kind.rawValue, systemImage: kind.symbol) }
                }
            } label: {
                chip(active ? model.kind.rawValue : "Más", selected: active, drop: true)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            Spacer(minLength: 4)
            SortMenu(model:model.activePane)
        }
        .lineLimit(1).padding(.horizontal, 21).frame(height: 46).padding(.bottom, 4)
    }

    private func chip(_ value: String, selected: Bool, drop: Bool = false) -> some View {
        HStack(spacing: 4) {
            Text(value)
            if drop { Image(systemName: "chevron.down").font(.system(size: 9)) }
        }
        .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
        .padding(.horizontal, 10).frame(height: 28)
        .foregroundStyle(selected ? Color.lupa : .secondary)
        .background(selected ? Color.lupa.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 7))
    }

    private var results: some View {
        ZStack {
            if model.root == Place.mac && !filtered {
                MacHome(model:model)
            } else {
            if model.showGrid {FilesGrid(model:model)} else {ResultList(model: model)}
            if model.matches.isEmpty {
                VStack(spacing: 10) {
                    if model.busy || model.searching || !model.indexing.isEmpty {
                        ProgressView().controlSize(.small)
                        Text(model.indexing.isEmpty ? "Buscando…" : model.indexing).foregroundStyle(.secondary)
                    } else {
                        Image(systemName: model.issue != nil ? "exclamationmark.triangle" :
                                filtered ? "magnifyingglass" : "folder")
                            .font(.system(size: 32, weight: .light)).foregroundStyle(.secondary).padding(.bottom, 4)
                        Text(model.issue != nil ? "Búsqueda incompleta" :
                             filtered ? "Sin coincidencias" : "No hay elementos visibles")
                            .font(.system(size: 17, weight: .semibold))
                        if model.issue != nil {
                            Button("Ver detalles") { model.showIssue() }
                        } else if filtered {
                            Text(model.exact ? "El nombre exacto debe incluir la extensión." :
                                    "Prueba con parte del nombre o cambia los filtros.").foregroundStyle(.secondary)
                            Button("Limpiar búsqueda") { model.resetFilters() }
                        } else {
                            if model.root==Place.shared {Text("Aquí aparecen los elementos compartidos de iCloud Drive.").foregroundStyle(.secondary)}
                            else {Button("Ir a carpeta…") { model.pick() }}
                        }
                    }
                }
            }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

}

private struct ResultStatus: View {
    @ObservedObject var model: Model
    @ObservedObject var info: SelectionInfo
    private var filtered: Bool { model.kind != .all || !model.text.isEmpty }

    var body: some View {
        HStack(spacing: 7) {
            if model.transferring || model.busy || model.searching || !model.indexing.isEmpty {
                ProgressView().controlSize(.small)
            } else if model.issue != nil {
                Button { model.showIssue() } label: {
                    Label("Aviso", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }.buttonStyle(.plain).help("Ver detalles")
            } else {
                Circle().fill(.teal).frame(width: 7, height: 7)
            }
            if let toast = model.toast { Text(toast).foregroundStyle(.primary).lineLimit(1).truncationMode(.middle) }
            else {
                Text(summary).monospacedDigit().lineLimit(1)
            }
            Spacer()
            if model.activePane !== model {
                let other=model.activePane
                SecondaryStatus(model:other,info:other.selectionInfo)
            } else if !model.matches.isEmpty && model.section == .files {
                if !filtered && !model.photoIndexes.isEmpty && model.photoIndexes.count < model.matches.count {
                    Button("Seleccionar fotos") { model.selectResults(model.photoIndexes) }
                        .buttonStyle(.plain).foregroundStyle(Color.lupa)
                        .help("Selecciona solo las imágenes de esta carpeta y mantiene las subcarpetas a la vista")
                        .disabled(model.searching || model.transferring)
                    Divider().frame(height: 13).padding(.horizontal, 3)
                }
                Button(model.kind == .image ? "Seleccionar todas" : "Seleccionar todo") {
                    model.selectAllResults()
                }
                .buttonStyle(.plain).foregroundStyle(Color.lupa)
                .help("Seleccionar todos los resultados (⌘A)")
                .disabled(model.searching || model.transferring)
                Menu {
                    Button("Buscar carpeta…") { model.present(.move,items:model.selection) }
                    ForEach(model.peers,id:\.paneNumber) { peer in
                        if let other=peer.root,other.isFileURL {
                            Button("Al panel \(peer.paneNumber) · "+Place.title(other)) {
                                model.transfer(model.selection.map(\.url),to:other,move:true)
                            }
                        }
                    }
                    Divider()
                    ForEach(model.destinations.prefix(40), id: \.path) { folder in
                        Button {
                            model.transfer(model.selection.map(\.url), to: folder.url, move: true)
                        } label: { Label(folder.name, systemImage: "folder") }
                    }
                    if !model.destinations.isEmpty { Divider() }
                    Button("Otra carpeta…") { model.transferDialog(model.selection, move: true) }
                } label: {
                    Label("Mover a", systemImage: "folder")
                }.fixedSize().padding(.leading, 8)
                 .disabled(info.count == 0 || model.searching || model.transferring)
            }
        }
        .font(.system(size: 12)).foregroundStyle(.secondary)
        .padding(.horizontal, 21).frame(height: 43)
        .background(.secondary.opacity(0.035))
    }

    private var summary: String {
        if model.section != .files {return model.section.rawValue}
        if info.count > 1 { return "\(info.count.formatted()) de \(model.matches.count.formatted()) seleccionados" }
        if model.directOnly {return "Solo esta carpeta · sin indexar"}
        if !model.indexing.isEmpty {return model.indexing}
        if model.busy { return "Leyendo \(model.indexed.formatted()) elementos…" }
        if model.searching { return "Buscando…" }
        if model.root == Place.mac && !filtered {return model.indexed == 0 ? "Escribe para iniciar la búsqueda global" : "\(model.indexed.formatted()) elementos en Todo el Mac"}
        if model.root == Place.recent && !filtered {return "Últimos archivos modificados · \(model.matches.count)"}
        if model.kind == .image && model.text.isEmpty { return model.matches.count == 1 ? "1 imagen" : "\(model.matches.count.formatted()) imágenes" }
        if filtered { return "\(model.matches.count.formatted()) de \(model.indexed.formatted())" }
        return model.matches.count == 1 ? "1 elemento" : "\(model.matches.count.formatted()) elementos"
    }
}

private struct Welcome: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 94, height: 94)
            Text("¿Qué carpeta quieres explorar?")
                .font(.system(size: 26, weight: .bold)).padding(.top, 8)
            Text("Lupa indexará los nombres y el texto de los documentos de esta carpeta y sus subcarpetas.")
                .font(.system(size: 14)).foregroundStyle(.secondary).padding(.top, 8)
            HStack(spacing: 12) {
                ForEach([Place.allMac]+Array(Place.shortcuts.prefix(3))+[Place.personal[0]]) { place in
                    Button { model.navigate(place.url) } label: {
                        VStack(spacing: 11) {
                            Image(systemName: place.icon).font(.system(size: 24, weight: .medium))
                                .foregroundStyle(Color.lupa)
                            Text(place.name).font(.system(size: 13, weight: .medium))
                        }.frame(width: 142, height: 90)
                            .background(.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
                            .overlay(RoundedRectangle(cornerRadius: 13).stroke(.secondary.opacity(0.16)))
                    }.buttonStyle(FlatButton()).help(place.name)
                }
            }.padding(.top, 30)
            Button("Personalizar Lupa…") { model.present(.settings) }
                    Button("Organización inteligente…") { model.present(.smart) }
                    if let root=model.activePane.root,root.isFileURL {
                        Button("Extraer archivos de subcarpetas aquí…") { model.activePane.extractHere() }
                        Button("Personalizar esta carpeta…") {
                            model.present(.decorate,items:[Entry(path:root.path,folder:true)])
                        }
                    }
                    Divider()
                    Button { model.pick() } label: {
                Label("Elegir otra carpeta…", systemImage: "folder.badge.plus")
                    .padding(.horizontal, 10)
            }.buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 25)
            Spacer()
            Label("El índice se guarda en este Mac. Puedes borrarlo desde el menú de opciones.", systemImage: "lock")
                .font(.system(size: 12)).foregroundStyle(.secondary).padding(.bottom, 22)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SortMenu: View {
    @ObservedObject var model: Model

    private var criterion: Binding<Order> {
        Binding(get: { model.order.criterion }, set: { option in
            if model.order.criterion != option { model.order = option }
        })
    }

    var body: some View {
        let automatic = model.order == .best
        let relevance = automatic && !model.text.isEmpty
        let direction: Order = automatic ? (model.root == Place.recent ? .date : .name) : model.order
        let action = direction.descending ? "Ordenar de forma ascendente" : "Ordenar de forma descendente"
        HStack(spacing: 3) {
            Menu {
                Picker("Ordenar por", selection: criterion) {
                    ForEach(Order.criteria, id: \.self) { option in
                        Text(option.title(searching: !model.text.isEmpty)).tag(option)
                    }
                }.pickerStyle(.inline)
            } label: {
                Text("Ordenar").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(automatic ? Color.secondary : Color.lupa)
            }.menuStyle(.borderlessButton).fixedSize()
                .help("Ordenar por · " + model.order.title(searching: !model.text.isEmpty))
            Button { model.order = direction.reversed } label: {
                Image(systemName: direction.descending ? "arrow.down" : "arrow.up")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 24, height: 26).contentShape(Rectangle())
            }.buttonStyle(FlatButton()).disabled(relevance)
                .accessibilityLabel(action)
                .help(relevance ? "Elige un criterio para cambiar el sentido" : action)
        }.fixedSize()
    }
}
