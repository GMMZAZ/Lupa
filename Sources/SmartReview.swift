import SwiftUI

struct SmartReview:View {
    @ObservedObject var model:Model
    let base:URL?
    @ViewState private var mode=SmartMode.storage
    @ViewState private var root:URL?
    @ViewState private var age=30
    @ViewState private var report:SmartReport?
    @ViewState private var selection=Set<String>()
    @ViewState private var ticket:UUID?
    @ViewState private var error:String?
    @ViewState private var confirm=false
    private var folder:URL {
        if mode == .desktop {return Place.shortcuts[2].url}
        if let root {return root}
        if let base,base.isFileURL {return base}
        return Place.shortcuts[0].url
    }
    private func reset() {ticket=nil;report=nil;selection=[];error=nil;confirm=false}
    private func analyze() {reset();ticket=UUID()}
    private func choose() {
        let picker=NSOpenPanel()
        picker.canChooseFiles=false
        picker.canChooseDirectories=true
        picker.directoryURL=folder
        if picker.runModal() == .OK,let url=picker.url {root=url.resolvingSymlinksInPath();analyze()}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:13) {
            Picker("",selection:$mode) {
                ForEach(SmartMode.allCases,id:\.self) {Text($0.rawValue).tag($0)}
            }.labelsHidden().pickerStyle(.segmented).onChange(of:mode){_,mode in
                reset()
                if mode == .desktop && model.style.desktop {analyze()}
            }
            Text(mode.help).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Image(systemName:"folder.fill").foregroundStyle(Color.lupa)
                Text((folder.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle).help(folder.path)
                Spacer()
                if mode == .installers || mode == .screens {
                    Picker("Más de",selection:$age) {
                        ForEach([1,7,30,90,180,365],id:\.self) {Text("\($0) días").tag($0)}
                    }.fixedSize().onChange(of:age){_,_ in reset()}
                }
                if mode != .desktop {Button("Elegir…",action:choose)}
                Button("Analizar",action:analyze).buttonStyle(.borderedProminent)
            }
            Divider()
            if let error {
                Text(error).foregroundStyle(.secondary)
                Spacer()
            } else if let report {
                if let warning=report.warning {Text(warning).font(.caption).foregroundStyle(.orange).lineLimit(2)}
                if !report.blocks.isEmpty {
                    SpaceMap(blocks:report.blocks) { entry in
                        if entry.kind == .folder {root=entry.url;analyze()}
                        else {model.act(.preview,on:entry)}
                    }
                } else if report.plans.isEmpty {
                    ContentUnavailableView("Sin resultados",systemImage:"checkmark.circle",description:Text("Puedes cambiar la carpeta o el análisis."))
                } else {
                    entries(report.plans)
                }
            } else if ticket != nil {
                VStack(spacing:16) {
                    ProgressView("Analizando en este Mac…")
                    Button("Cancelar análisis",action:reset)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ContentUnavailableView("Elige una carpeta y pulsa Analizar",systemImage:"sparkles",
                    description:Text("Revisa los resultados antes de mover archivos. No se elimina nada automáticamente."))
            }
            Divider()
            HStack {
                if mode == .desktop {
                    Toggle("Proponer cada hora",isOn:$model.style.desktop).onChange(of:model.style.desktop){_,_ in model.refreshDesktop()}
                } else {
                    Button("Mis temas…"){ model.sheet=WorkspaceRequest(action:.topics,items:[],base:base) }
                }
                if mode == .storage,root != nil {Button("Volver al inicio"){root=nil;analyze()}}
                Spacer()
                if let report,!report.plans.isEmpty {
                    Text("\(selection.count) de \(report.plans.count)").foregroundStyle(.secondary)
                    if mode == .desktop {
                        Button("Seleccionar todos"){selection=Set(report.plans.map(\.id))}
                    }
                    Button(mode == .desktop ? "Mover…":"Enviar a la Papelera…") {confirm=true}
                        .disabled(selection.isEmpty || model.transferring)
                }
            }
        }.padding(20)
        .onAppear {if model.style.desktop && !model.desktopPlans.isEmpty {mode = .desktop}}
        .task(id:ticket) {
            guard let token=ticket else {return}
            let location=folder,excluded=model.excluded,days=age,kind=mode
            let worker=Task.detached(priority:.utility) {try SmartReport.scan(kind,root:location,excluded:excluded,age:days)}
            do {
                let output=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
                if !Task.isCancelled,token==ticket {report=output}
            } catch {if !Task.isCancelled,token==ticket {self.error=error.localizedDescription}}
        }
        .alert(mode == .desktop ? "¿Mover \(selection.count) elementos?" : "¿Enviar \(selection.count) elementos a la Papelera?",isPresented:$confirm) {
            Button("Cancelar",role:.cancel){}
            Button("Confirmar",role:mode == .desktop ? nil:.destructive) {
                let chosen=report?.plans.filter{selection.contains($0.id)} ?? []
                model.applySmart(chosen,mode:mode)
            }
        } message:{
            Text(mode == .similar ? "Las fotos similares pueden ser distintas. Se conservará la foto de la derecha." : "Puedes deshacer el movimiento desde Historial.")
        }
    }
    private func caption(_ plan:Proposal)->String {
        if let app=report?.installedMatches[plan.id] {return "Posible coincidencia en Aplicaciones · "+app}
        if mode == .installers {return "Instalación sin confirmar"}
        return plan.rule.map{"Mover a "+$0.rawValue} ?? "Revisar"
    }
    private func entries(_ plans:[Proposal])->some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:8) {
                ForEach(plans) { plan in
                    HStack {
                        Toggle(plan.entry.name,isOn:Binding(get:{selection.contains(plan.id)},set:{ value in
                            if value {selection.insert(plan.id)} else {selection.remove(plan.id)}
                        })).labelsHidden().accessibilityLabel(plan.entry.name)
                        SmartFile(entry:plan.entry,large:mode == .similar,caption:caption(plan),model:model)
                        if let keeper=plan.keeper {
                            Divider()
                            SmartFile(entry:keeper,large:true,caption:"Conservar",model:model)
                        }
                    }
                    Divider()
                }
            }
        }
    }
}

private struct SmartFile:View {
    let entry:Entry
    let large:Bool
    let caption:String
    let model:Model
    var body:some View {
        HStack {
            SmartThumbnail(entry:entry).frame(width:large ? 98:32,height:large ? 80:32)
            VStack(alignment:.leading,spacing:3) {
                Text(caption).font(.caption).foregroundStyle(Color.lupa)
                Text(entry.name).fontWeight(.medium)
                Text(entry.parent).font(.caption).foregroundStyle(.secondary)
                if let size=entry.bytes {Text(ByteCountFormatter.string(fromByteCount:Int64(size),countStyle:.file)).font(.caption)}
            }.lineLimit(1).truncationMode(.middle)
            Spacer()
            Button {model.act(.preview,on:entry)} label:{Image(systemName:"eye")}.buttonStyle(.plain)
        }.frame(maxWidth:.infinity,alignment:.leading).help(entry.path)
    }
}
private struct SmartThumbnail:NSViewRepresentable {
    let entry:Entry
    func makeNSView(context:Context)->ThumbnailView {
        let image=ThumbnailView()
        image.imageScaling = .scaleProportionallyUpOrDown
        return image
    }
    func updateNSView(_ view:ThumbnailView,context:Context){view.show(entry,hidden:false)}
}

private struct SpaceMap:View {
    let blocks:[StorageBlock]
    let open:(Entry)->Void
    private let colors:[Color]=[.lupa,.teal,.indigo,.orange,.pink,.cyan,.purple,.green]
    var body:some View {
        let group=Array(blocks.prefix(23))
        let total=blocks.reduce(0){$0+$1.size}
        let remainder=total-group.reduce(0){$0+$1.size}
        let visible=group+(remainder>0 ? [StorageBlock(entry:Entry(path:"/Otros"),size:remainder)]:[])
        HStack(spacing:18) {
            GeometryReader { geo in
                let frames=StorageBlock.layout(visible,in:CGRect(origin:.zero,size:geo.size))
                ZStack(alignment:.topLeading) {
                    ForEach(visible.indices,id:\.self) { i in
                        let block=visible[i], frame=frames[i]
                        Button {if i<group.count {open(block.entry)}} label:{
                            RoundedRectangle(cornerRadius:7).fill(colors[i%colors.count].opacity(0.23))
                                .overlay(alignment:.topLeading) {
                                    if frame.width>56 && frame.height>30 {
                                        VStack(alignment:.leading) {
                                            Text(block.entry.name).fontWeight(.medium).lineLimit(1)
                                            if frame.height>50 {Text(block.label).font(.caption)}
                                        }.padding(7)
                                    }
                                }
                        }.buttonStyle(.plain)
                            .frame(width:max(0,frame.width-3),height:max(0,frame.height-3))
                            .position(x:frame.midX,y:frame.midY).help(block.entry.name+" · "+block.label)
                    }
                }.frame(width:geo.size.width,height:geo.size.height)
            }
            VStack(alignment:.leading) {
                Text(ByteCountFormatter.string(fromByteCount:Int64(total),countStyle:.file)).font(.title2.bold())
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:10) {
                        ForEach(blocks) {block in
                            Button {open(block.entry)} label:{
                                HStack {
                                    Text(block.entry.name).lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    Text(block.label).font(.caption).foregroundStyle(.secondary)
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.frame(width:240)
        }
    }
}
