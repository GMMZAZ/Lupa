import SwiftUI
import FoundationModels
import ApplicationServices

final class QuickPanel:NSPanel {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
}

final class QuickState:ObservableObject {
    @Published var text="" {didSet {if text != oldValue {lookup()}}}
    @Published var index=0
    @Published var items=[Entry]()
    @Published var suggestions=[String]()
    @Published var loading=false
    @Published var explanation=""
    @Published var thinking=false
    var task:Task<Void,Never>?
    var aiTask:Task<Void,Never>?
    let model:Model
    var choose:((String,Entry?)->Void)?
    var count:Int {suggestions.count+items.count}
    var height:CGFloat {CGFloat(130+max(1,count)*49)}
    init(_ m:Model){model=m}
    func lookup() {
        task?.cancel()
        aiTask?.cancel()
        thinking=false
        explanation=""
        index=0;items=[];loading=false
        let input=text
        let command=Command.parse(input)
        if input.isEmpty {suggestions=Array(Command.tips.prefix(6));return}
        if command != nil {suggestions=[input];return}
        let folded=normalized(input)
        suggestions=Array(zip(Command.tips,Command.foldedTips).filter{$1.hasPrefix(folded)}.prefix(2).map(\.0))
        model.prepareQuickSearch()
        guard let path=model.indexURL else {return}
        let entries=model.visibleIndex,limit=6-suggestions.count,lookup=model.pathLookup
        let query=Query.interpret(input)
        loading=true
        task=Task.detached(priority:.userInitiated){[weak self] in
            do {
                try await Task.sleep(nanoseconds:60_000_000)
                let rows=try Model.quick(query,path:path,index:entries,limit:limit,lookup:lookup)
                try Task.checkCancellation()
                Task { @MainActor [weak self] in
                    guard let self,self.text==input else {return}
                    self.items=Array(rows.prefix(6-self.suggestions.count));self.loading=false
                }
            } catch {}
        }
    }
    func enter() {
        if suggestions.indices.contains(index) {choose?(suggestions[index],nil);return}
        let i=index-suggestions.count
        choose?(text,items.indices.contains(i) ? items[i] : nil)
    }
    func interpret() {
        guard !text.isEmpty,!thinking else {return}
        if #available(macOS 26.0,*),SystemLanguageModel.default.availability == .available {
            thinking=true
            let input=text
            aiTask=Task { @MainActor [weak self] in
                let session=LanguageModelSession(instructions:"""
                Traduce la petición en una sola línea, sin comillas ni explicación, para el buscador de archivos Lupa. Devuelve únicamente términos de búsqueda o una de las acciones siguientes si se pide explícitamente: \(Command.tips.joined(separator:", ")). Para búsquedas elimina verbos, pronombres y palabras genéricas como 'apuntes' si hay un tema específico. Conserva los filtros ayer, hoy, esta semana, tipo:pdf, tipo:png o peso:>100mb cuando proceda. No inventes datos.
                """)
                do {
                    let result=try await session.respond(to:input)
                    try Task.checkCancellation()
                    guard let self,self.text==input else {return}
                    let line=String(result.content.prefix(180)).trimmingCharacters(in:.whitespacesAndNewlines)
                    if !line.isEmpty && !line.contains("\n") {self.text=line}
                    self.explanation="Sugerencia local · Revísala antes de pulsar Intro"
                    self.thinking=false
                } catch {
                    if !Task.isCancelled {self?.explanation="No se pudo interpretar. Puedes seguir escribiendo.";self?.thinking=false}
                }
            }
        } else {explanation="El modelo local de Apple no está disponible."}
    }
}

struct QuickView:View {
    @ObservedObject var state:QuickState
    @FocusState private var focused:Bool
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:14){
                Image(systemName:"magnifyingglass").font(.title2).foregroundStyle(Color.lupa)
                TextField("Busca archivos o escribe una orden…",text:$state.text)
                    .focused($focused).textFieldStyle(.plain).font(.system(size:20))
                    .onSubmit {state.enter()}
                if state.loading || state.thinking {ProgressView().controlSize(.small)}
                Button {state.interpret()} label:{Image(systemName:"sparkles").font(.title3).foregroundStyle(Color.lupa)}
                    .help("Reformular con el modelo local de Apple. Solo se utiliza el texto escrito.").buttonStyle(.plain).disabled(state.text.isEmpty || state.thinking)
            }.padding(.horizontal,22).frame(height:68)
            Divider()
            VStack(alignment:.leading,spacing:3){
                if state.count == 0 {
                    Text(state.loading ? "Buscando…" : "Pulsa Intro para abrir la búsqueda en Lupa").foregroundStyle(.secondary).padding(10)
                }
                ForEach(0..<state.count,id:\.self) { i in
                    let n=i-state.suggestions.count
                    let item=state.items.indices.contains(n) ? state.items[n]:nil
                    Button {state.index=i;state.enter()} label:{
                        HStack(spacing:12){
                            if let item {ResultIcon(entry:item, hidden:state.model.hidden).allowsHitTesting(false).frame(width:28,height:28)}
                            else {Image(systemName:"command").font(.title3).foregroundStyle(Color.lupa).frame(width:28)}
                            VStack(alignment:.leading,spacing:2) {
                                Text(item?.name ?? (state.suggestions.indices.contains(i) ? state.suggestions[i]:"")).font(.system(size:14,weight:.medium)).lineLimit(1)
                                if let item {Text(item.passage?.snippet ?? item.parent).lineLimit(1).font(.caption).foregroundStyle(.secondary)}
                            }
                            Spacer()
                            if i==state.index {Key("↩")}
                        }.padding(.horizontal,12).frame(height:46)
                            .background(i==state.index ? Color.lupa.opacity(0.14):Color.clear,in:RoundedRectangle(cornerRadius:10))
                    }.buttonStyle(FlatButton())
                }
                Spacer(minLength:0)
            }.padding(10)
            Divider()
            HStack {
                Text(state.explanation.isEmpty ? (state.model.root.map{Place.title($0)} ?? "Elige una carpeta en Lupa") : state.explanation).lineLimit(1)
                Spacer()
                Key("↑↓");Text("Elegir");Key("⌘↩");Text("Ver todo");Key("Esc")
            }.font(.callout).foregroundStyle(.secondary).padding(.horizontal,18).frame(height:40)
        }.background(.regularMaterial,in:RoundedRectangle(cornerRadius:22))
            .overlay(RoundedRectangle(cornerRadius:22).stroke(.secondary.opacity(0.23)))
            .onAppear {focused=true}
            .onChange(of:state.count,initial:true) {_,_ in
                guard let window=(NSApp.delegate as? App)?.quick else {return}
                var frame=window.frame
                frame.origin.y=frame.maxY-state.height
                frame.size.height=state.height
                window.setFrame(frame,display:true)
            }
    }
}

extension App {
    func closeQuick() {
        quick?.orderOut(nil)
        state?.task?.cancel()
        state?.aiTask?.cancel()
        state=nil;quick=nil
    }
    func toggleQuick() {
        if quick != nil {closeQuick();return}
        model.activated()
        model.previousApp=NSWorkspace.shared.frontmostApplication
        let s=QuickState(model)
        state=s
        s.lookup()
        s.choose={ [weak self] value,entry in
            guard let self else {return}
            self.closeQuick()
            if let entry {
                if entry.kind == .folder || (entry.passage?.page ?? 0)>0 {self.show()}
                self.model.act(.open,on:entry)
            } else if let command=Command.parse(value) {self.execute(command,fromQuick:true)}
            else {self.startSearch(value)}
        }
        let screen=(NSScreen.screens.first{$0.frame.contains(NSEvent.mouseLocation)} ?? NSScreen.main)!.visibleFrame
        let frame=NSRect(x:screen.midX-326,y:screen.midY-170,width:652,height:422)
        let panel=QuickPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.backgroundColor = .clear
        panel.isOpaque=false
        panel.isFloatingPanel=true
        panel.hidesOnDeactivate=false
        panel.hasShadow=true
        panel.level = .floating
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        quick=panel
        let host=NSHostingView(rootView:QuickView(state:s))
        host.sizingOptions=[]
        panel.contentView=host
        panel.delegate=self
        panel.makeKeyAndOrderFront(nil)
    }
    func windowDidResignKey(_ notification:Notification) {
        if let quick,notification.object as? NSWindow === quick {
            DispatchQueue.main.async { [weak self] in if self?.quick === quick && !quick.isKeyWindow {self?.closeQuick()} }
        }
    }
    func startSearch(_ value:String) {
        show()
        if model.root==nil {model.navigate(Place.mac)}
        guard model.root != nil else {return}
        model.runReview(.files)
        model.resetFilters()
        model.text=value
        model.focusToken+=1
    }
    func execute(_ command:Command,fromQuick:Bool=false) {
        switch command {
        case .location(let name):
            show()
            if name=="airdrop" || name=="red" {model.openSystemPlace(name=="red" ? "Network":"AirDrop");return}
            let alias=["mac":"todo el mac","videos":"peliculas","icloud":"icloud drive"][name] ?? name
            if let destination=Place.known.first(where:{normalized($0.name)==alias}) {model.navigate(destination.url)}
        case .window(let direction):arrange(direction)
        case .launch(let app):
            let ids=Command.apps
            if let id=ids[app],let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) {NSWorkspace.shared.open(url)}
            else {show();model.notify("Aplicación no disponible")}
        case .closeOthers(let name):
            guard let keep=Command.apps[name],!NSRunningApplication.runningApplications(withBundleIdentifier:keep).isEmpty else {
                show();model.notify("La app que quieres conservar no está abierta");return
            }
            let candidates=NSWorkspace.shared.runningApplications.filter{
                $0.activationPolicy == .regular && $0.bundleIdentifier != keep && $0.bundleIdentifier != "com.apple.finder" && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
            }
            guard !candidates.isEmpty else {show();model.notify("No hay otras aplicaciones abiertas");return}
            show()
            let names=candidates.compactMap(\.localizedName).sorted().joined(separator:", ")
            if model.confirmed("¿Solicitar el cierre de estas aplicaciones?",names+"\n\nGuarda tu trabajo antes de continuar. Lupa y Finder quedarán abiertos. No se forzará ninguna salida.","Solicitar cierre") {
                for app in candidates {_ = app.terminate()}
            }
        case .organize:
            show()
            if model.root != Place.shortcuts[0].url {model.navigate(Place.shortcuts[0].url)}
            model.runReview(.review)
        case .history:show();model.runReview(.history)
        case .heavy:show();model.runReview(.heavy)
        case .duplicates:show();model.runReview(.duplicates)
        case .refresh:show();model.scan()
        case .folder:show();model.nameDialog()
        case .preview:show();model.act(.preview)
        case .path:show();model.act(.copyPath)
        case .convert(let format):
            show()
            let files:[Entry]
            if fromQuick && model.previousApp?.bundleIdentifier=="com.apple.finder" {
                do {files=try finderImages()} catch {NSAlert(error:error).runModal();return}
            } else {files=model.activePane.selection}
            guard !files.isEmpty,files.allSatisfy({$0.kind == .image}) else {model.notify("Selecciona imágenes en Lupa");return}
            guard model.confirmed("Convertir a "+format.uppercased(),files.prefix(4).map(\.name).joined(separator:"\n")+"\n\nSe crearán \(files.count) copias junto a los originales.","Convertir") else {return}
            model.notify("Convirtiendo…")
            DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                do {
                    for file in files {try autoreleasepool {_ = try Files.convert(file.url,to:format)}}
                    DispatchQueue.main.async { [weak self] in self?.model.scan();self?.model.notify("Copias creadas") }
                } catch {DispatchQueue.main.async {NSAlert(error:error).runModal()}}
            }
        }
    }

    private func finderImages() throws -> [Entry] {
        let source="""
        tell application "Finder"
            set paths to {}
            repeat with f in (get selection)
                set end of paths to POSIX path of (f as alias)
            end repeat
            return paths
        end tell
        """
        var details:NSDictionary?
        guard let list=NSAppleScript(source:source)?.executeAndReturnError(&details),details==nil else {
            throw LupaError("No se pudo leer la selección de Finder. Puedes seleccionar las imágenes en Lupa.")
        }
        guard list.numberOfItems>0 else {throw LupaError("Selecciona una o varias imágenes en Finder.")}
        return (1...list.numberOfItems).compactMap{idx in
            guard let path=list.atIndex(idx)?.stringValue else {return nil}
            return Entry(path:path)
        }
    }

    private func arrange(_ direction:String) {
        guard let previous=model.previousApp, let origin=NSScreen.screens.first else {return}
        let area=(NSScreen.screens.first{$0.frame.contains(NSEvent.mouseLocation)} ?? origin).visibleFrame
        func desired(_ size:CGSize)->CGRect {
            if direction=="izquierda" || direction=="derecha" {
                return CGRect(x:direction=="izquierda" ? area.minX:area.midX,y:area.minY,width:area.width/2,height:area.height)
            }
            if direction.hasPrefix("centr") {
                return CGRect(x:area.midX-size.width/2,y:area.midY-size.height/2,width:size.width,height:size.height)
            }
            return area
        }
        if previous.processIdentifier==ProcessInfo.processInfo.processIdentifier {
            window.setFrame(desired(window.frame.size),display:true,animate:true)
            return
        }
        guard AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary) else {return}
        let target=AXUIElementCreateApplication(previous.processIdentifier)
        var ref:CFTypeRef?
        guard AXUIElementCopyAttributeValue(target,kAXFocusedWindowAttribute as CFString,&ref) == .success,let ref else {show();model.notify("No hay ventana activa");return}
        let win=ref as! AXUIElement
        var val:CFTypeRef?
        var size=CGSize.zero
        guard AXUIElementCopyAttributeValue(win,kAXSizeAttribute as CFString,&val) == .success,let val,AXValueGetValue(val as! AXValue,.cgSize,&size) else {return}
        let frame=desired(size)
        var position=CGPoint(x:frame.minX,y:origin.frame.maxY-frame.maxY)
        size=frame.size
        let resized=AXUIElementSetAttributeValue(win,kAXSizeAttribute as CFString,AXValueCreate(.cgSize,&size)!)
        let moved=AXUIElementSetAttributeValue(win,kAXPositionAttribute as CFString,AXValueCreate(.cgPoint,&position)!)
        if moved != .success || resized != .success {show();model.notify("La aplicación no permite ajustar esa ventana")}
    }
}
