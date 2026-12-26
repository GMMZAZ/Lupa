import SwiftUI

struct FolderMark:Codable,Equatable {
    var color:Accent = .violet
    var symbol="star.fill"
    var emoji=""
    static let symbols=["","star.fill","graduationcap.fill","atom","book.fill","camera.fill","heart.fill","airplane","doc.fill","house.fill","wrench.fill","music.note"]
    func render(full:Bool)->NSImage {
        NSImage(size:NSSize(width:128,height:128),flipped:false) { rect in
            let folder=full ? FolderIcon.full:FolderIcon.empty
            folder.draw(in:rect)
            // Tint the folder silhouette, preserving the light of the original paper.
            let layer=NSImage(size:rect.size,flipped:false) { box in
                folder.draw(in:box)
                color.color.withAlphaComponent(0.9).setFill()
                NSRect(x:0,y:0,width:box.width,height:box.height*0.75).fill(using:.sourceAtop)
                return true
            }
            layer.draw(in:rect)
            let size=rect.width*0.34
            let target=NSRect(x:rect.midX-size/2,y:rect.midY-size*0.72,width:size,height:size)
            if let first=emoji.first {
                let text=NSAttributedString(string:String(first),attributes:[.font:NSFont.systemFont(ofSize:size*0.9)])
                let d=text.size()
                text.draw(at:NSPoint(x:target.midX-d.width/2,y:target.midY-d.height/2))
            } else if !symbol.isEmpty,let image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)?.withSymbolConfiguration(.init(paletteColors:[.white])) {
                let ratio=min(size/image.size.width,size/image.size.height)
                let w=image.size.width*ratio,h=image.size.height*ratio
                image.draw(in:NSRect(x:target.midX-w/2,y:target.midY-h/2,width:w,height:h))
            }
            return true
        }
    }
}

final class FolderMarks {
    static let shared=FolderMarks()
    private(set) var marks=[String:FolderMark]()
    private(set) var revision=0
    func restore(_ defaults:UserDefaults) {
        marks=defaults.data(forKey:"folderMarks").flatMap{try? JSONDecoder().decode([String:FolderMark].self,from:$0)} ?? [:]
        revision+=1
    }
    private func persist(_ defaults:UserDefaults?) {
        revision+=1
        defaults?.set(try? JSONEncoder().encode(marks),forKey:"folderMarks")
    }
    func set(_ mark:FolderMark?,items:[Entry],defaults:UserDefaults?) {
        for item in items where item.kind == .folder {marks[item.path]=mark}
        persist(defaults)
    }
    func icon(_ path:String,full:Bool)->NSImage {
        marks[path]?.render(full:full) ?? (full ? FolderIcon.full:FolderIcon.empty)
    }
    func follow(_ op:OperationRecord,defaults:UserDefaults?,reverse:Bool=false) {
        guard !marks.isEmpty else {return}
        var changed=false
        for member in op.members ?? [op] {
            let from=reverse ? member.new:member.old, to=reverse ? member.old:member.new
            for key in Array(marks.keys) where key==from || key.hasPrefix(from+"/") {
                marks[to + key.dropFirst(from.count)]=marks.removeValue(forKey:key)
                changed=true
            }
        }
        if changed {persist(defaults)}
    }
}

struct WorkspaceSheet:View {
    @ObservedObject var model:Model
    let request:WorkspaceRequest
    var body:some View {
        VStack(spacing:0) {
            HStack {
                Text(request.action.rawValue).font(.title2.bold())
                Spacer()
                Button {model.sheet=nil} label:{ Image(systemName:"xmark.circle.fill").font(.title2).foregroundStyle(.secondary) }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction).help("Cerrar")
            }.padding(.horizontal,22).padding(.vertical,15)
            Divider()
            switch request.action {
            case .settings:AppearanceSettings(model:model)
            case .decorate:DecorateFolders(model:model,items:request.items)
            case .smart:SmartReview(model:model,base:request.base)
            case .topics:TopicEditor(model:model)
            case .move:DestinationPicker(model:model,items:request.items)
            default:BatchReview(model:model,request:request)
            }
        }.frame(width:request.action == .smart ? 790:665,height:request.action == .decorate ? 420:560)
        .background(Color(nsColor:.windowBackgroundColor))
    }
}

struct Palette:View {
    @Binding var accent:Accent
    var body:some View {
        HStack(spacing:11) {
            ForEach(Accent.allCases.filter{$0 != .custom},id:\.self) { value in
                Button {accent=value} label:{
                    Circle().fill(Color(nsColor:value.color)).frame(width:24,height:24)
                        .overlay {if value==accent {Image(systemName:"checkmark").bold().foregroundStyle(.white).shadow(radius:1)}}
                }.buttonStyle(.plain).help(value.rawValue).accessibilityLabel(value.rawValue)
            }
        }
    }
}

struct AppearanceSettings:View {
    @ObservedObject var model:Model
    @ViewState private var section=0
    var body:some View {
        VStack(spacing:0) {
            Picker("",selection:$section) {
                Text("Aspecto").tag(0)
                Text("Distribución").tag(1)
                Text("Barra lateral").tag(2)
                Text("Comportamiento").tag(3)
            }.labelsHidden().pickerStyle(.segmented).padding(18)
            Form {
                switch section {
                case 0:
                    Section("Interfaz") {
                        Picker("Apariencia",selection:$model.style.appearance) {
                            Text("Sistema").tag(0)
                            Text("Clara").tag(1)
                            Text("Oscura").tag(2)
                        }.pickerStyle(.segmented)
                        LabeledContent("Color · "+model.style.accent.rawValue) { Palette(accent:$model.style.accent) }
                        ColorPicker("Color personalizado",selection:Binding(
                            get:{Color(nsColor:Accent.color(model.style.customRGB))},
                            set:{ color in
                                guard let rgb=NSColor(color).usingColorSpace(.sRGB) else {return}
                                let r=Int((rgb.redComponent*255).rounded()),g=Int((rgb.greenComponent*255).rounded()),b=Int((rgb.blueComponent*255).rounded())
                                model.style.customRGB=r*65536+g*256+b
                                model.style.accent = .custom
                            }),supportsOpacity:false)
                        Slider(value:$model.style.wash,in:0...0.26,step:0.01) {Text("Tinte del fondo")}
                    }
                    Section("Archivos") {
                        Slider(value:$model.style.tileWidth,in:90...190,step:4) {Text("Iconos · \(Int(model.style.tileWidth)) pt")}
                        Toggle("Lista compacta",isOn:$model.style.compact)
                        Toggle("Mostrar fechas",isOn:$model.style.showDates)
                        Toggle("Mostrar tamaños",isOn:$model.style.showSizes)
                    }
                case 1:
                    Section("Ventana") {
                        Toggle("Barra lateral",isOn:$model.style.sidebar)
                        Toggle("Buscador arriba",isOn:$model.style.searchOnTop)
                        Toggle("Mostrar filtros al navegar",isOn:$model.style.filters)
                        Toggle("Barra de estado",isOn:$model.style.status)
                        Picker("División inicial",selection:$model.style.stacked) {
                            Text("Lado a lado").tag(false)
                            Text("Uno sobre otro").tag(true)
                        }
                    }
                    Section("Inspector") {
                        Toggle("Vista previa lateral",isOn:$model.style.preview)
                        Slider(value:$model.style.previewWidth,in:200...430,step:5){Text("Ancho · \(Int(model.style.previewWidth)) pt")}
                    }
                case 2:
                    Section("Orden de favoritos") {
                        ForEach(model.orderedFavorites) {place in
                            HStack {
                                Toggle(place.name,isOn:Binding(get:{!model.style.hiddenFavorites.contains(place.id)},set:{ value in
                                    if value {model.style.hiddenFavorites.remove(place.id)} else {model.style.hiddenFavorites.insert(place.id)}
                                })).toggleStyle(.checkbox)
                                Spacer()
                                Button {model.shiftFavorite(place.id,-1)} label:{Image(systemName:"arrow.up")}
                                    .disabled(place.id==model.orderedFavorites.first?.id).help("Subir")
                                Button {model.shiftFavorite(place.id,1)} label:{Image(systemName:"arrow.down")}
                                    .disabled(place.id==model.orderedFavorites.last?.id).help("Bajar")
                            }.buttonStyle(.borderless)
                        }
                    }
                    Section("Accesos visibles") {
                        ForEach(["Recientes","AirDrop","Favoritos","Discos externos","Organizar","Clasificar por tema","Inteligente","Duplicados","Más pesados","Historial"],id:\.self) { name in
                            Toggle(name,isOn:Binding(get:{!model.style.hiddenTools.contains(name)},set:{ value in
                                if value {model.style.hiddenTools.remove(name)} else {model.style.hiddenTools.insert(name)}
                            }))
                        }
                    }
                default:
                    Section("Arrastre") {
                        Toggle("Abrir carpetas al mantener el cursor encima",isOn:$model.style.spring)
                        Slider(value:$model.style.delay,in:0.3...1.5,step:0.1) {Text("Espera · \(model.style.delay,specifier:"%.1f") s")}.disabled(!model.style.spring)
                    }
                    Section("Sugerencias locales") {
                        Toggle("Usar el historial de movimientos para sugerir carpetas",isOn:$model.style.learn)
                        Toggle("Proponer orden para el Escritorio cada hora",isOn:$model.style.desktop)
                            .onChange(of:model.style.desktop) {_,_ in model.refreshDesktop()}
                        Text("Las sugerencias se revisan en Inteligente. Puedes borrar el historial en la barra lateral.").foregroundStyle(.secondary)
                    }
                }
            }.formStyle(.grouped)
            Divider()
            HStack {
                Button("Restablecer diseño") {
                    let prior=model.style
                    model.style=LayoutOptions()
                    model.style.desktop=prior.desktop
                    model.style.learn=prior.learn
                    model.style.spring=prior.spring
                    model.style.delay=prior.delay
                    model.sidebarWidth=198
                    model.defaults?.removeObject(forKey:"sidebarWidth")
                }
                Spacer()
                Button("Listo"){model.sheet=nil}.keyboardShortcut(.defaultAction)
            }.padding(16)
        }
    }
}
struct DecorateFolders:View {
    @ObservedObject var model:Model
    let items:[Entry]
    @ViewState private var mark=FolderMark()
    func save(_ value:FolderMark?) {
        FolderMarks.shared.set(value,items:items,defaults:model.defaults)
        model.peers.forEach{$0.objectWillChange.send()}
        model.sheet=nil
    }
    var body:some View {
        VStack(spacing:16) {
            Image(nsImage:mark.render(full:true)).resizable().frame(width:100,height:100)
            Palette(accent:$mark.color)
            HStack {
                ForEach(FolderMark.symbols,id:\.self) { icon in
                    Button {mark.symbol=icon;mark.emoji=""} label:{
                        Image(systemName:icon.isEmpty ? "nosign":icon).frame(width:24,height:24)
                            .foregroundStyle(mark.symbol == icon && mark.emoji.isEmpty ? Color.lupa:Color.secondary)
                    }.buttonStyle(.plain)
                }
                TextField("Emoji",text:$mark.emoji).frame(width:60)
                    .onChange(of:mark.emoji) {_,text in mark.emoji=String(text.prefix(1))}
            }
            Text("Solo cambia cómo se ven en Lupa. Elige un emoji con ⌃⌘Espacio.").foregroundStyle(.secondary)
            Spacer()
            HStack {
                Button("Quitar diseño"){save(nil)}
                Spacer()
                Button("Aplicar a \(items.count)"){save(mark)}.keyboardShortcut(.defaultAction)
            }
        }.padding(24).onAppear {if let first=items.first,let previous=FolderMarks.shared.marks[first.path]{mark=previous}}
    }
}
