import SwiftUI


struct Sidebar: View {
    @ObservedObject var model:Model
    let root:URL
    func visible(_ name:String)->Bool { !model.style.hiddenTools.contains(name) }
    func button(_ title:String,_ icon:String,_ active:Bool,mark:FolderMark?=nil,_ action:@escaping()->Void)->some View {
        Button(action:action) {
            HStack(spacing:9) {
                if let mark {
                    Image(nsImage:mark.render(full:false)).resizable().frame(width:18,height:18)
                } else {Image(systemName:icon).frame(width:18).foregroundStyle(Color.lupa)}
                Text(title).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.9)
                Spacer(minLength:0)
            }.padding(.horizontal,9).frame(height:28)
                .background(active ? Color.lupa.opacity(0.13):.clear,in:RoundedRectangle(cornerRadius:8))
        }.buttonStyle(FlatButton())
    }
    func label(_ text:String)->some View {
        Text(text).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary).padding(.leading,9).padding(.top,12).padding(.bottom,3)
    }
    @ViewBuilder
    func dropFolder<Content: View>(_ url: URL, @ViewBuilder content: () -> Content) -> some View {
        if url.isFileURL {
            SidebarFolder(model: model, folder: url, content: content())
                .frame(maxWidth: .infinity)
        } else {
            content()
        }
    }

    func place(_ p:Place)->some View {
        let active = model.section == .files && p.url.path == model.activePane.root?.path && p.url.scheme == model.activePane.root?.scheme
        return dropFolder(p.url) {
            button(p.name,p.icon,active,mark:FolderMarks.shared.marks[p.url.path]){
                if p.url.isFileURL {model.activePane.showLocation(p.url)} else {model.showLocation(p.url)}
            }
                .help(p.url.isFileURL ? p.url.path:p.name)
                .contextMenu {
                    Button("Abrir en otra pestaña"){model.newTab(p.url)}
                    if p.url.isFileURL && model.peers.count<3 { Button("Abrir en un panel nuevo"){model.addPane(at:p.url)} }
                    if p.url.isFileURL {
                        Button("Mostrar en Finder"){NSWorkspace.shared.open(p.url)}
                        Button("Personalizar carpeta…"){model.present(.decorate,items:[Entry(path:p.id,folder:true)])}
                        if model.favorites.contains(p.id) { Button("Quitar de favoritos"){model.toggleFavorite(p.url)} }
                        if model.orderedFavorites.contains(where:{$0.id==p.id}) {
                            Button("Ocultar en la barra lateral"){model.style.hiddenFavorites.insert(p.id)}
                        }
                    }
                }
        }
    }
    var body: some View {
        VStack(spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:1) {
                    place(Place.allMac).padding(.top,10)
                    if visible("Recientes") { place(Place.recents).help("Los últimos 250 archivos modificados") }
                    if visible("AirDrop") { button("AirDrop","dot.radiowaves.left.and.right",false){model.openSystemPlace("AirDrop")}.help("Abrir AirDrop en Finder") }
                    if visible("Favoritos") {
                    label("Favoritos")
                    ForEach(model.orderedFavorites.filter{!model.style.hiddenFavorites.contains($0.id)}) { place($0) }
                    }
                    let external=model.volumes.filter{$0.url.path != "/"}
                    if visible("Discos externos") && !external.isEmpty {
                        label("Discos externos")
                        ForEach(external){place($0)}
                    }
                    label("Herramientas")
                    if visible("Organizar") { button("Organizar","tray.2",model.section == .review){model.runReview(.review)} }
                    if visible("Inteligente") {
                        let count=model.desktopPlans.count
                        button(count>0 ? "Inteligente (\(count))":"Inteligente","sparkles",false){model.present(.smart)}
                    }
                    if visible("Clasificar por tema") {
                    let ready = model.studyPlans.count
                    button(ready == 0 ? "Clasificar por tema" : "Clasificar por tema (\(ready))",
                           "text.magnifyingglass", model.section == .subjects) { model.openStudyInbox() }
                    }
                    if visible("Duplicados") { button("Duplicados","square.on.square",model.section == .duplicates){model.runReview(.duplicates)} }
                    if visible("Más pesados") { button("Más pesados","externaldrive",model.section == .heavy){model.runReview(.heavy)} }
                    if visible("Historial") { button("Historial","clock.arrow.circlepath",model.section == .history){model.runReview(.history)} }
                }.padding(.horizontal,10)
            }
            Divider()
            Button {model.toggleHUD?()} label:{
                HStack{Image(systemName:"command");Text("Lupa rápida");Spacer();Key("⌥␣")}.padding(.horizontal,16).frame(height:43)
            }.buttonStyle(FlatButton()).foregroundStyle(.secondary)
        }.background(Color.lupa.opacity(0.045))
    }
}
struct TabStrip:View {
    @ObservedObject var model:Model
    var body:some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:6){
                ForEach(Array(model.tabs.enumerated()),id:\.offset) { i,url in
                    HStack {
                        Button(Place.title(url)){model.switchTab(i)}.lineLimit(1)
                        Button {model.closeTab(i)} label:{Image(systemName:"xmark").font(.caption2)}
                    }.buttonStyle(FlatButton()).padding(.horizontal,12).frame(height:28)
                        .background(i==model.currentTab ? Color.lupa.opacity(0.14):Color.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:8))
                }
            }.padding(.horizontal,18)
        }.frame(height:34).padding(.top,6)
    }
}

struct Review:View {
    @ObservedObject var model:Model
    let root:URL
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Button {model.runReview(.files)} label:{Image(systemName:"chevron.left")}.help("Volver a los archivos")
                Text(model.section.rawValue).font(.title2.bold())
                Spacer()
                if model.organizing {ProgressView().controlSize(.small)}
                if model.section == .review && !model.proposals.isEmpty {
                    Button("Organizar \(model.proposals.count)"){model.applyPlans(model.proposals)}.buttonStyle(.borderedProminent).disabled(model.organizing)
                }
                if model.section == .history {
                    Button("Borrar historial…") {
                        if model.confirmed("¿Borrar el historial de movimientos?","Se perderá la opción de deshacerlos.","Borrar historial") {
                            model.operations=[];model.saveHistory()
                        }
                    }.disabled(model.transferring)
                }
            }
            if model.section == .review {
                Text("Mueve los archivos de esta carpeta a subcarpetas por tipo. Se omiten las descargas recientes e incompletas.").foregroundStyle(.secondary)
                HStack {
                    ForEach(Rule.allCases,id:\.self) {rule in
                        Toggle(rule.rawValue,isOn:Binding(get:{model.enabledRules.contains(rule)},set:{ on in
                            if on {model.enabledRules.insert(rule)} else {model.enabledRules.remove(rule)}
                            model.defaults?.set(model.enabledRules.map(\.rawValue),forKey:"rules")
                            model.runReview(.review)
                        }))
                    }
                }
                Button("Revisar documentos recientes por tema") { model.openStudyInbox() }
                Toggle("Organizar las nuevas descargas después de 24 h mientras Lupa esté abierta",isOn:Binding(get:{model.autoOrganize},set:{on in
                    if on && !model.confirmed("¿Organizar Descargas automáticamente?","Se aplicarán las categorías marcadas a las descargas nuevas. Los documentos que Lupa puede analizar por tema se revisan aparte. Puedes deshacer los movimientos en Historial.","Activar") {return}
                    model.autoOrganize=on
                    model.defaults?.set(on,forKey:"autoOrganize")
                    model.defaults?.set(Date(),forKey:"autoStart")
                })).toggleStyle(.switch).controlSize(.small)
            }
            if model.section == .duplicates {
                if !model.repeatedApps.isEmpty {
                    Text("Aplicaciones repetidas · \(model.repeatedApps.count)").font(.headline)
                    Text("Se agrupan por identificador. Las versiones pueden ser distintas. El botón de carpeta muestra cada instalación en Finder.").foregroundStyle(.secondary)
                }
                if !model.proposals.isEmpty && model.repeatedApps.isEmpty {
                    Text("Se conserva el archivo más antiguo por fecha de modificación. Revisa las rutas antes de enviar una copia a la Papelera.").foregroundStyle(.secondary)
                }
            }
            Divider()
            ScrollView {
                LazyVStack(alignment:.leading,spacing:10) {
                    if model.section == .history {
                        if model.operations.isEmpty {Text("Todavía no hay movimientos.").foregroundStyle(.secondary)}
                        ForEach(model.operations) {op in
                            HStack {
                                VStack(alignment:.leading,spacing:5){
                                    Text(op.members == nil ? op.action+" · "+(op.old as NSString).lastPathComponent : op.action).fontWeight(.medium)
                                    Text(op.old+" → "+op.new).font(.callout).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle).help(op.old+" → "+op.new)
                                }
                                Spacer()
                                Button("Deshacer"){model.undo(op)}.disabled(model.transferring)
                            }
                            Divider()
                        }
                    } else {
                        if model.section == .duplicates {
                            ForEach(model.repeatedApps) { group in
                                ApplicationCopies(group:group)
                                Divider()
                            }
                            if !model.repeatedApps.isEmpty && !model.proposals.isEmpty {
                                Text("Archivos idénticos · Se conserva el más antiguo").font(.headline)
                            }
                        }
                        if model.proposals.isEmpty && model.repeatedApps.isEmpty && !model.organizing {Text("No hay archivos para revisar.").foregroundStyle(.secondary)}
                        ForEach(model.proposals) {p in
                            HStack(spacing:12){
                                ResultIcon(entry:p.entry, hidden:model.hidden).allowsHitTesting(false).frame(width:30,height:30)
                                VStack(alignment:.leading,spacing:4){
                                    Text(p.entry.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                    Text(p.rule.map{"→ "+$0.rawValue} ?? p.entry.path).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(p.entry.path)
                                    if let keeper=p.keeper {
                                        Text("Conservar · "+keeper.path).foregroundStyle(Color.lupa).lineLimit(1).truncationMode(.middle).help(keeper.path)
                                    }
                                }
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount:Int64(p.entry.bytes ?? 0),countStyle:.file)).font(.callout).foregroundStyle(.secondary)
                                Button{model.act(.reveal,on:p.entry)}label:{Image(systemName:"folder")}
                                if model.section != .heavy {
                                    Button(p.rule==nil ? "Papelera…":"Mover…"){model.applyPlans([p])}.disabled(model.organizing)
                                }
                            }.padding(.vertical,4)
                            Divider()
                        }
                    }
                }
            }
        }.padding(22).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}

struct MacHome:View {
    @ObservedObject var model:Model

    private func tile(_ place:Place)->some View {
        Button {model.navigate(place.url)} label:{
            HStack(spacing:11) {
                Image(systemName:place.icon).font(.system(size:20,weight:.medium))
                    .foregroundStyle(Color.lupa).frame(width:36,height:36)
                    .background(Color.lupa.opacity(0.09),in:RoundedRectangle(cornerRadius:10))
                Text(place.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Spacer(minLength:0)
                Image(systemName:"chevron.right").font(.caption2).foregroundStyle(.tertiary)
            }.padding(.horizontal,13).frame(height:62)
                .background(.secondary.opacity(0.045),in:RoundedRectangle(cornerRadius:13))
                .overlay(RoundedRectangle(cornerRadius:13).stroke(.secondary.opacity(0.12)))
        }.buttonStyle(FlatButton()).help(place.url.path)
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                HStack(alignment:.center,spacing:15) {
                    Image(systemName:"desktopcomputer").foregroundStyle(Color.lupa).font(.system(size:34))
                    VStack(alignment:.leading,spacing:4){
                        Text("Todo el Mac").font(.system(size:22,weight:.semibold))
                        Text("Busca por nombre o por el texto de un documento.").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Incluir carpeta…"){model.editSources(add:true)}
                }
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:3),spacing:12) {
                    ForEach(Array(Place.shortcuts.prefix(3)) + [Place.personal[0],Place.apps,Place.recents]){tile($0)}
                }
                Divider()
                Text("Alcance de la búsqueda").font(.headline)
                Text("Incluye tu carpeta personal, Aplicaciones, la carpeta compartida del Mac y las carpetas de nube disponibles. Se omiten las bibliotecas del sistema, los archivos sin permiso y las exclusiones que hayas elegido.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                ForEach(model.extraSources,id:\.self) { path in
                    HStack {
                        Image(systemName:"folder").foregroundStyle(Color.lupa)
                        Text(path).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Quitar"){model.editSources(add:false,path:path)}
                    }
                }
                if !model.excluded.isEmpty {
                    Text("Carpetas excluidas · "+model.excluded.map{($0 as NSString).lastPathComponent}.joined(separator:", ")).foregroundStyle(.secondary).font(.caption)
                }
                Label("El índice se guarda en este Mac. Puedes borrarlo desde el menú de opciones.",systemImage:"lock").font(.caption).foregroundStyle(.secondary)
            }.padding(26).frame(maxWidth:.infinity,alignment:.leading)
        }
    }
}
