import AppKit
import PDFKit
import SwiftUI

@main
struct WindowTests {
    static func wait(_ seconds: TimeInterval = 5, until condition: () -> Bool) -> Bool {
        let limit = Date().addingTimeInterval(seconds)
        repeat {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            if condition() { return true }
        } while Date() < limit
        return false
    }

    static func capture(_ w: NSWindow, _ name: String) throws {
        let view = w.contentView!
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: image)
        let png = image.representation(using: .png, properties: [:])!
        try png.write(to: URL(fileURLWithPath: "build/\(name).png"))
    }

    static func checkIcons(_ model: Model, _ window: NSWindow, _ base: URL) throws {
        let fm = FileManager.default
        let root = base.appendingPathComponent("Carpetas", isDirectory: true)
        let empty = root.appendingPathComponent("Vacía", isDirectory: true)
        let docs = root.appendingPathComponent("Documentos", isDirectory: true)
        let images = root.appendingPathComponent("Imágenes", isDirectory: true)
        let hidden = root.appendingPathComponent("Solo ocultos", isDirectory: true)
        for folder in [empty, docs, images.appendingPathComponent("Viaje"), hidden] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data().write(to: docs.appendingPathComponent("Notas.txt"))
        try Data().write(to: hidden.appendingPathComponent(".DS_Store"))
        precondition(FolderIcon.hasContents(root.appendingPathComponent("No existe"), hidden: false) == nil)
        precondition(FolderIcon.hasContents(empty, hidden: false) == false)
        precondition(FolderIcon.hasContents(images, hidden: false) == true)
        precondition(FolderIcon.hasContents(hidden, hidden: false) == false)
        precondition(FolderIcon.hasContents(hidden, hidden: true) == true)
        if model.hidden { model.showHidden() }
        model.showGrid = true
        model.navigate(root)
        func icon(_ row: Int) -> NSImage? {
            guard model.matches.indices.contains(row) else { return nil }
            let tile: NSView?
            if model.showGrid {
                guard model.grid?.revision == model.revision else { return nil }
                tile = model.grid?.item(at: IndexPath(item: row, section: 0))?.view
            } else {
                guard model.table?.revision == model.revision else { return nil }
                tile = model.table?.view(atColumn: 0, row: row, makeIfNecessary: false)
            }
            return tile?.subviews.compactMap { $0 as? ThumbnailView }.first?.image
        }
        func shows(_ url: URL, _ expected: NSImage) -> Bool {
            guard let row = model.matches.firstIndex(where: { $0.path == url.path }) else { return false }
            return icon(row) === expected
        }
        func foldersReady() -> Bool {
            !model.busy && !model.searching && shows(empty, FolderIcon.empty) && shows(docs, FolderIcon.full) &&
                shows(images, FolderIcon.full) && shows(hidden, FolderIcon.empty)
        }
        precondition(wait { foldersReady() })
        try capture(window,"Carpetas")
        let first = empty.appendingPathComponent("Primero.txt")
        let previous = try Scanner.scan(root, hidden: false)
        try Data().write(to: first)
        let updated = try Scanner.update(previous, paths: [first.path], root: root, hidden: false, excluded: [])
        let stamp = try empty.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        precondition(updated.entries.first(where: { $0.path == empty.path })?.modified == stamp)
        if !wait(4, until: { model.activated(); return shows(empty, FolderIcon.full) }) {
            model.scan()
            precondition(wait { shows(empty, FolderIcon.full) })
        }
        try fm.removeItem(at: first)
        if !wait(4, until: { model.activated(); return foldersReady() }) {
            model.scan()
            precondition(wait { foldersReady() })
        }
        model.showGrid = false
        precondition(wait { foldersReady() })
        try capture(window,"CarpetasLista")
        model.showHidden()
        precondition(wait { shows(hidden, FolderIcon.full) })
        model.showHidden()
        precondition(wait { foldersReady() })
        print("OK · carpetas vacías, archivos, subcarpetas, ocultos y cambio de contenido")
        fflush(stdout)

        // Compare icons of real app bundles without launching them.
        func raster(_ image: NSImage) -> Data {
            let buffer = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:64,pixelsHigh:64,bitsPerSample:8,
                                          samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                                          bytesPerRow:0,bitsPerPixel:0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:buffer)
            image.draw(in:NSRect(x:0,y:0,width:64,height:64),from:.zero,operation:.copy,fraction:1)
            NSGraphicsContext.restoreGraphicsState()
            return buffer.representation(using:.png,properties:[:])!
        }
        model.showGrid = true
        model.navigate(Place.applications)
        precondition(wait(10) { !model.busy && !model.searching && model.matches.contains { $0.ext == "app" } })
        precondition(!model.matches.contains { $0.kind == .folder && $0.name == "Utilities" })
        let utilities = try Scanner.scan(Place.systemApps.appendingPathComponent("Utilities"), hidden: false, direct: true).entries.filter { $0.ext == "app" }
        for item in utilities {
            precondition(model.matches.filter { $0.key == item.key }.count == 1, "Utilidad ausente o repetida")
        }
        print("Utilidades en Aplicaciones",utilities.count)
        let rows = model.matches.indices.filter { model.matches[$0].ext == "app" }.prefix(3)
        precondition(rows.count >= 2)
        let expected = rows.map { raster(FileIcon.application(at: model.matches[$0].path)) }
        precondition(Set(expected).count > 1)
        func actual() -> [Data] { rows.compactMap { icon($0).map(raster) } }
        let ready = wait { actual() == expected }
        if !ready {
            print("Iconos", actual().map(\.count), expected.map(\.count), Set(actual()).count)
            fflush(stdout)
            for (i,png) in (actual() + expected).enumerated() {
                try png.write(to: URL(fileURLWithPath:"build/iconTest-\(i).png"))
            }
            try capture(window,"AplicacionesError")
        }
        precondition(ready, "Faltan iconos de aplicación en cuadrícula")
        try capture(window,"Aplicaciones")
        model.showGrid = false
        precondition(wait { actual() == expected }, "Faltan iconos de aplicación en lista")
        try capture(window,"AplicacionesLista")
        let drawn = rows.compactMap { row -> Data? in
            guard let cell = model.table?.view(atColumn: 0, row: row, makeIfNecessary: false),
                  let view = cell.subviews.first(where: { $0 is ThumbnailView }),
                  let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            return bitmap.representation(using: .png, properties: [:])
        }
        precondition(Set(drawn).count > 1, "Los iconos dibujados en lista deben ser distintos")
        let reused = ThumbnailView()
        reused.show(Entry(path:empty.path, folder:true), hidden:false)
        reused.show(model.matches[rows.first!], hidden:false)
        precondition(wait { reused.image.map(raster) == expected.first })
        print("OK · iconos individuales de aplicaciones en cuadrícula, lista y vista reutilizada")
    }

    static func main() throws {
        let fm = FileManager.default
        let fixture = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("build/\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: fixture) }
        let root = fixture.appendingPathComponent("Estudio", isDirectory: true)
        let names = ["Identidad/Atlas.pdf", "Propuestas/Atlas · propuesta.pages", "Fotografía/Atlas.jpg",
                     "Identidad/Atlas-logotipo.svg", "Web/Atlas.jsx", "Archivo/Manual Atlas.pdf",
                     "Campaña/Vídeo Atlas.mov", "Archivo/.oculto", "Apuntes.txt"]
        for (i, path) in names.enumerated() {
            let item = root.appendingPathComponent(path)
            try fm.createDirectory(at: item.deletingLastPathComponent(), withIntermediateDirectories: true)
            if item.pathExtension == "pdf" {
                let c=CGContext(item as CFURL,mediaBox:nil,nil)!
                c.beginPDFPage(nil); c.endPDFPage(); c.closePDF()
            } else {try Data(repeating: 65, count: (i+1) * 7500).write(to: item)}
            try fm.setAttributes([.modificationDate:Date(timeIntervalSinceNow:-1800-Double(i))],ofItemAtPath:item.path)
        }
        let pdf=root.appendingPathComponent("isduhfsif.pdf")
        let ctx=CGContext(pdf as CFURL, mediaBox:nil, nil)!
        for line in ["Portada","Física y electromagnetismo. El campo eléctrico."] {
            ctx.beginPDFPage(nil)
            ctx.textPosition=CGPoint(x:55,y:300)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string:line,attributes:[.font:NSFont.systemFont(ofSize:16)])),ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.applicationIconImage = NSImage(contentsOfFile: "build/Lupa.iconset/icon_256x256.png")
        LocalIndex.directory=fixture.appendingPathComponent("Cache")
        let sandbox=fixture.appendingPathComponent("descargas")
        let external=fixture.appendingPathComponent("Otra",isDirectory:true)
        let m = Model(defaults:nil,sources:[external,root,root.appendingPathComponent("Web"),sandbox])
        m.volumes=Place.volumes()
        m.finderPlaces=Place.finderFavorites()
        print("Finder",m.finderPlaces.map(\.name),m.volumes.map(\.name))
        let controller = App(model: m)
        controller.makeWindow()
        let w = controller.window!
        w.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        w.appearance = NSAppearance(named: .aqua)
        w.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        try capture(w, "Inicio")
        m.choose(root)
        m.text = "atlas"
        precondition(wait { !m.busy && !m.searching && m.table?.numberOfRows == 7 }, "No se muestran los siete resultados")
        precondition(m.table?.current != nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        try capture(w, "Resultados")
        m.table?.move(1)
        precondition(m.table?.selectedRow == 1)
        m.kind = .document
        precondition(wait { m.table?.numberOfRows == 3 })
        m.text = "atlas.pdf"
        m.exact = true
        precondition(wait { m.table?.current?.name == "Atlas.pdf" && m.table?.numberOfRows == 1 })
        w.appearance = NSAppearance(named: .darkAqua)
        w.setContentSize(NSSize(width: 920, height: 535))
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        try capture(w, "Oscuro")
        m.resetFilters()
        m.text = "nuevo"
        precondition(wait { m.table?.numberOfRows == 0 })
        let newFile = root.appendingPathComponent("Nuevo.txt")
        try Data().write(to: newFile)
        let live = wait(6) { m.activated(); return m.table?.current?.name == "Nuevo.txt" }
        print("FSEvents: \(live ? "OK" : "no disponible")")
        if !live { m.scan(); precondition(wait { m.table?.numberOfRows == 1 }) }
        w.setContentSize(NSSize(width:1040,height:624))
        m.text = "fisca electromagnetismo"
        let visible=wait {m.table?.current?.passage?.page==2}
        if !visible {
            print("Fallo de página",m.matches.map(\.name),m.indexed,m.indexing,m.issue as Any,m.visibleIndex.map(\.name))
            print("BD",try LocalIndex(m.indexURL!,readOnly:true).matches(.interpret(m.text)).map(\.name))
            fflush(stdout)
        }
        precondition(visible,"No se ve el resultado por contenido")
        try capture(w,"Texto")
        let pdfInfo = InfoState()
        pdfInfo.load(Entry(path:pdf.path))
        precondition(wait { pdfInfo.facts?.details.contains { $0.id == "Páginas" && $0.text == "2" } == true })
        let folderInfo = InfoState()
        folderInfo.load(Entry(path:root.path,folder:true))
        precondition(wait { folderInfo.facts?.general.contains { $0.id == "Contenido" } == true })
        print("OK · información de PDF y tamaño de carpeta")
        let quick=QuickState(m)
        quick.text="fisca"
        precondition(wait {quick.items.first?.passage?.page==2})
        let q=QuickPanel(contentRect:NSMakeRect(-20000,-20000,652,422),styleMask:[.borderless],backing:.buffered,defer:false)
        let host=NSHostingView(rootView:QuickView(state:quick))
        host.sizingOptions=[]
        q.contentView=host
        q.setContentSize(NSSize(width:652,height:quick.height))
        q.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        try capture(q,"Rapida")
        q.orderOut(nil)
        m.scope = .name
        precondition(wait {m.table?.numberOfRows==0})
        m.scope = .content
        precondition(wait {m.table?.current?.passage?.page==2})
        m.resetFilters()
        precondition(wait{m.matches.count==9 && m.table?.numberOfRows==9},"La navegación debe mostrar solo hijos directos")
        func drag(_ view:NSView,_ from:NSPoint,_ to:NSPoint) {
            func event(_ type:NSEvent.EventType,_ p:NSPoint)->NSEvent {
                NSEvent.mouseEvent(with:type,location:view.convert(p,to:nil),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            }
            let up=event(.leftMouseUp,to)
            app.postEvent(up,atStart:true)
            app.postEvent(event(.leftMouseDragged,to),atStart:true)
            let click=event(.leftMouseDown,from)
            w.sendEvent(click)
            while let next=app.nextEvent(matching:[.leftMouseDragged,.leftMouseUp],until:Date(),inMode:.default,dequeue:true){w.sendEvent(next);if next.type == .leftMouseUp {break}}
            RunLoop.main.run(until:Date().addingTimeInterval(0.25))
        }
        func handle(_ v:NSView)->ResizeHandle? {
            if let h=v as? ResizeHandle{return h}
            return v.subviews.compactMap{handle($0)}.first
        }
        let h=handle(w.contentView!)!
        drag(h,NSPoint(x:4,y:40),NSPoint(x:68,y:40))
        print("Ancho",m.sidebarWidth);fflush(stdout)
        precondition(abs(m.sidebarWidth-262)<1)
        let table=m.table!
        drag(table,NSPoint(x:9,y:8),NSPoint(x:200,y:145))
        print("Lista",table.selectedRowIndexes);fflush(stdout)
        precondition(table.selectedRowIndexes==IndexSet(0...2))
        m.table?.selectRowIndexes([0,1],byExtendingSelection:false)
        precondition(m.selection.count==2)
        m.newTab(root.appendingPathComponent("Web"))
        precondition(wait{m.matches.first?.name=="Atlas.jsx"})
        m.closeTab(1)
        precondition(wait{m.root?.path==root.path && m.matches.count==9})
        m.showGrid=true
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        let grid=m.grid!
        print("Grid",grid.bounds,grid.visibleItems().count);fflush(stdout)
        drag(grid,NSPoint(x:5,y:5),NSPoint(x:230,y:130))
        print("Selección cuadrícula",grid.selectionIndexPaths);fflush(stdout)
        try capture(w,"Cuadricula")
        precondition(m.selection.count==2)
        print("Resaltados",grid.visibleItems().filter{$0.isSelected}.count);fflush(stdout)
        precondition(grid.visibleItems().filter{$0.isSelected}.count==2)
        m.sidebarWidth=198
        m.showGrid=false
        m.runReview(.review)
        precondition(wait{!m.organizing})
        try capture(w,"Organizar")
        m.runReview(.files)
        let testURL=URL(string:"lupa-guim://buscar?q=f%C3%ADsica%20y%20m%C3%A1s")!
        precondition(SearchLink.query(testURL)=="física y más")
        precondition(SearchLink.query(URL(string:"lupa-guim://borrar?q=todo")!)==nil)
        m.text = "oculto"
        m.showHidden()
        precondition(wait { m.table?.current?.name == ".oculto" })
        m.text = ""
        m.choose(root.appendingPathComponent("Propuestas"))
        m.choose(root.appendingPathComponent("Fotografía"))
        precondition(wait { m.table?.current?.name == "Atlas.jpg" && m.table?.numberOfRows == 1 })
        try fm.createDirectory(at:sandbox,withIntermediateDirectories:true)
        for name in ["primero.txt","segundo.txt","otro.txt"] {
            let item=sandbox.appendingPathComponent(name)
            try (name=="otro.txt" ? "abc" : "xyz").write(to:item,atomically:true,encoding:.utf8)
            try fm.setAttributes([.modificationDate:Date(timeIntervalSinceNow:-1000)],ofItemAtPath:item.path)
        }
        let entries=try Scanner.scan(sandbox,hidden:false).entries
        let dup=try Files.duplicates(entries)
        precondition(dup.count==1 && dup[0].entry.name != "otro.txt")
        let plans=Files.plans(entries,rules:[.documents])
        precondition(plans.count==3)
        let op=try Files.apply(plans[0])
        precondition(fm.fileExists(atPath:op.new) && !fm.fileExists(atPath:op.old))
        try "conflicto".write(toFile:op.old,atomically:true,encoding:.utf8)
        do {try Files.undo(op);fatalError("Sobrescritura")} catch {}
        try fm.removeItem(atPath:op.old)
        try Files.undo(op)
        precondition(!fm.fileExists(atPath:op.new) && fm.fileExists(atPath:op.old))
        print("OK · contenido, barra, pestañas, multiselección, duplicados, organizar, historial y conflictos")
        try fm.createDirectory(at:external,withIntermediateDirectories:true)
        let extra=external.appendingPathComponent("sin nombre.txt")
        try "Teoría del electromagnetismo".write(to:extra,atomically:true,encoding:.utf8)
        m.excluded=[sandbox.path]
        m.navigate(root)
        m.text="electromagnetismo"
        precondition(wait {m.matches.count==1 && m.matches.first?.passage?.page==2},"No se encontró el PDF en la carpeta")
        m.showLocation(Place.mac)
        precondition(m.text=="electromagnetismo" && m.root==Place.mac)
        precondition(wait(10) {!m.busy && !m.searching && m.matches.count==2 && m.table?.numberOfRows==2},"No se combinaron las dos ubicaciones")
        precondition(m.matches.contains{$0.name==extra.lastPathComponent})
        precondition(m.visibleIndex.filter{$0.name=="Atlas.jsx"}.count==1)
        precondition(!m.visibleIndex.contains{$0.path.hasPrefix(sandbox.path)})
        let quickGlobal=QuickState(m)
        quickGlobal.text="electromagnetismo"
        precondition(wait {quickGlobal.items.count==2})
        w.appearance=NSAppearance(named:.aqua)
        w.setContentSize(NSSize(width:1120,height:770))
        RunLoop.main.run(until:Date().addingTimeInterval(0.35))
        try capture(w,"Global")
        let added=external.appendingPathComponent("Física y química.txt")
        try "Teorema de Gauss".write(to:added,atomically:true,encoding:.utf8)
        m.text="gauss"
        let updated=wait(7){m.activated();return m.matches.first?.name==added.lastPathComponent}
        if live {precondition(updated,"No se ha actualizado el segundo origen")}
        m.text="electromagnetismo"
        m.changeSearchLocation(root)
        precondition(wait{m.matches.count==1 && m.matches[0].name=="isduhfsif.pdf"})
        m.navigate(Place.mac)
        precondition(wait{!m.busy && !m.searching && m.matches.isEmpty})
        try capture(w,"Mac")
        m.navigate(Place.recent)
        precondition(wait{!m.busy && !m.searching && m.matches.contains{$0.name==extra.lastPathComponent}})
        m.goBack()
        precondition(wait{!m.busy && m.root==Place.mac})
        m.kind = .document
        precondition(wait{m.matches.contains{$0.name==extra.lastPathComponent}})
        m.resetFilters()
        m.navigate(root)
        m.newTab(Place.mac)
        precondition(m.virtual && m.currentTab==1)
        m.closeTab(1)
        precondition(m.root?.path==root.path && !m.virtual)
        print("OK · Todo el Mac, documentos de dos carpetas, buscador rápido, filtros, exclusiones, carpetas solapadas, recientes y pestañas")
        try checkIcons(m, w, fixture)
        m.runReview(.duplicates)
        precondition(wait(15){ !m.organizing })
        let groups = m.repeatedApps
        print("Aplicaciones repetidas", groups.count, "instalaciones", groups.flatMap(\.installs).count)
        precondition(groups.allSatisfy{ $0.installs.count > 1 })
        try capture(w, "AppsRepetidas")
        let bundles = fixture.appendingPathComponent("Apps")
        for (i,key) in ["test.same","test.other","test.same"].enumerated() {
            let folder = bundles.appendingPathComponent("Sample \(i).app/Contents")
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
            try PropertyListEncoder().encode(["CFBundleIdentifier":key,"CFBundleShortVersionString":String(i)]).write(to:folder.appendingPathComponent("Info.plist"))
        }
        let samples = try Scanner.scan(bundles,hidden:false).entries
        let testGroups = try RepeatedApp.find(in:samples + samples)
        precondition(testGroups.count == 1 && testGroups.first?.installs.count == 2)
        precondition(Set(testGroups[0].installs.map(\.version)) == ["0","2"])
        m.forget()
        precondition(m.root == nil && m.matches.isEmpty)
        w.orderOut(nil)
        print("OK · ventana, lista, filtros, selección, actualización, cambio de carpeta y archivos ocultos")
        withExtendedLifetime(controller) {}
    }
}
