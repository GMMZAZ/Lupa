import AppKit

// Drive the registered AppKit destinations without sending mouse events to other apps.
private final class Drop: NSObject, NSDraggingInfo {
    let source = FileDrag()
    var draggingSource: Any? { source }
    var draggingLocation = NSPoint.zero
    var draggingDestinationWindow: NSWindow?
    let draggingSourceOperationMask = NSDragOperation.move
    let draggedImageLocation = NSPoint.zero
    let draggedImage: NSImage? = nil
    let draggingPasteboard = NSPasteboard(name: .drag)
    let draggingSequenceNumber = 1
    var draggingFormation = NSDraggingFormation.pile
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
    func slideDraggedImage(to screenPoint: NSPoint) {}
    override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?,
                                classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey : Any] = [:],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}

final class MockPressure: NSEvent {
    var point = NSPoint.zero
    override var locationInWindow: NSPoint { point }
    override var pressureBehavior: NSEvent.PressureBehavior { .primaryDeepClick }
    override var stage: Int { 2 }
}

@main struct PhotoTests {
    static func wait(_ condition: () -> Bool) {
        let until = Date().addingTimeInterval(10)
        repeat {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            if condition() { return }
        } while Date() < until
        fatalError("Tiempo de espera agotado")
    }
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let fm = FileManager.default
        let fixture = URL(fileURLWithPath:fm.currentDirectoryPath,isDirectory:true)
            .appendingPathComponent("build/photos-\(UUID())",isDirectory:true)
        defer { try? fm.removeItem(at: fixture) }
        let root = fixture.appendingPathComponent("Pictures", isDirectory:true)
        let destination = root.appendingPathComponent("iPhone 6s", isDirectory:true)
        try fm.createDirectory(at:destination,withIntermediateDirectories:true)
        LocalIndex.directory = fixture.appendingPathComponent("Cache")
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:128,pixelsHigh:128,bitsPerSample:8,
                                      samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                                      bytesPerRow:0,bitsPerPixel:0)!
        memset(bitmap.bitmapData!, 231, bitmap.bytesPerRow * 128)
        let data = bitmap.representation(using:.png,properties:[:])!
        for i in 0..<952 {try data.write(to:root.appendingPathComponent("Foto \(i).png"))}
        let video = root.appendingPathComponent("Video.mov")
        try Data().write(to: video)
        let existing = destination.appendingPathComponent("Foto 0.png")
        try Data([1]).write(to: existing)
        let m = Model(defaults:nil,sources:[root])
        let controller = App(model:m)
        controller.makeWindow()
        let w = controller.window!
        w.setFrameOrigin(NSPoint(x:-20000,y:-20000))
        w.orderFrontRegardless()
        m.showGrid = true
        let start = ProcessInfo.processInfo.systemUptime
        m.navigate(root)
        wait { m.grid?.item(at:IndexPath(item:2,section:0)) != nil }
        print("Primeros elementos (ms)", (ProcessInfo.processInfo.systemUptime-start)*1000)
        let grid = m.grid!
        wait { !m.busy && !m.searching && m.matches.count == 954 && grid.revision == m.revision }
        precondition(m.photoIndexes.count == 952)
        m.selectResults(m.photoIndexes)
        precondition(m.selection.count == 952 && m.selection.allSatisfy{$0.kind == .image})
        precondition(!grid.selectionIndexes.contains(0))
        grid.select([0])
        let revision = m.revision
        m.scan()
        wait { !m.busy && !m.searching }
        precondition(revision == m.revision, "Recarga innecesaria")
        func mouse(_ type: NSEvent.EventType, _ point: NSPoint, _ mods: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.mouseEvent(with:type,location:point,modifierFlags:mods,timestamp:ProcessInfo.processInfo.systemUptime,
                               windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        func point(_ item: Int, title: Bool = false) -> NSPoint {
            let frame = grid.item(at:IndexPath(item:item,section:0))!.view.frame
            return grid.convert(NSPoint(x:frame.midX,y:frame.minY + (title ? 108 : 48)), to:nil)
        }
        var previewed = [String]()
        m.preview = { previewed.append($0.path) }
        func checkActions(_ view: NSView, _ point: NSPoint, row: Int) {
            let item = m.matches[row]
            let previous = previewed.count
            view.quickLook(with: mouse(.mouseMoved, point))
            precondition(previewed.count == previous + 1 && previewed.last == item.path)
            precondition(m.selection.first?.path == item.path)
            view.mouseDown(with: mouse(.leftMouseDown,point))
            let press = MockPressure()
            press.point = point
            view.pressureChange(with: press)
            view.pressureChange(with: press)
            view.mouseUp(with: mouse(.leftMouseUp,point))
            precondition(previewed.count == previous + 2 && previewed.last == item.path)
            let menu = view.menu(for: mouse(.rightMouseDown, point))!
            let sort = menu.item(withTitle:"Ordenar por")!.submenu!
            precondition(sort.items.map(\.title) == ["Automático","Nombre","Fecha de modificación","Tamaño","Tipo de archivo"])
            precondition(sort.items.first?.state == .on)
            let button = menu.item(withTitle: "Obtener información")!
            precondition(NSApp.sendAction(button.action!, to: button.target, from: button))
            let panel = controller.infoPanel!
            panel.setFrameOrigin(NSPoint(x:-20000,y:-20000))
            precondition(panel.title == "Información de " + item.name)
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))
            let content = panel.contentView!
            content.layoutSubtreeIfNeeded()
            let shot = content.bitmapImageRepForCachingDisplay(in:content.bounds)!
            content.cacheDisplay(in:content.bounds,to:shot)
            try! shot.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/Info.png"))
            panel.close()
        }
        checkActions(grid,point(4),row:4)
        print("OK · vista rápida e información en cuadrícula")
        var costs = [Double]()
        for i in 0..<40 {
            let item = 1 + i % 8
            let p = point(item)
            let down = mouse(.leftMouseDown, p)
            let now = ProcessInfo.processInfo.systemUptime
            w.sendEvent(down)
            w.contentView!.displayIfNeeded()
            costs.append((ProcessInfo.processInfo.systemUptime-now)*1000)
            precondition(grid.selectionIndexes == [item] && m.selection.first?.path == m.matches[item].path)
            precondition(grid.item(at:IndexPath(item:item,section:0))!.isSelected)
            w.sendEvent(mouse(.leftMouseUp, p))
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
        }
        print("40/40 portadas. Clic y dibujo en ms, mediana", costs.sorted()[20], "p95", costs.sorted()[37], "máximo", costs.max()!)
        fflush(stdout)
        func click(_ p: NSPoint, _ mods: NSEvent.ModifierFlags = []) {
            w.sendEvent(mouse(.leftMouseDown,p,mods))
            w.sendEvent(mouse(.leftMouseUp,p,mods))
        }
        click(point(2,title:true))
        precondition(grid.selectionIndexes == [2])
        click(point(5), .shift)
        precondition(grid.selectionIndexes == IndexSet(2...5))
        click(point(3), .command)
        precondition(grid.selectionIndexes == [2,4,5])
        let drop = Drop()
        drop.draggingDestinationWindow = w
        drop.draggingLocation = point(0)
        let frame = NSRect(x:0,y:0,width:40,height:40)
        precondition(drop.source.draggingItems(m.selection,frame:frame).count == 3)
        let folderTile=grid.item(at:IndexPath(item:0,section:0)) as! TileItem
        let image=folderTile.cover
        let center=image.convert(NSPoint(x:image.bounds.midX,y:image.bounds.midY),to:nil)
        let host=w as! ExplorerWindow
        drop.draggingLocation=point(0,title:true)
        precondition(grid.draggingEntered(drop) == .move)
        grid.draggingExited(drop)
        drop.draggingLocation=center
        precondition(host.draggingEntered(drop) == .move)
        wait {image.opening>0.85}
        image.displayIfNeeded()
        host.draggingExited(drop)
        wait {image.opening==0}
        precondition(grid.enclosingScrollView!.draggingEntered(drop) == .move)
        grid.enclosingScrollView!.draggingExited(drop)
        precondition(grid.draggingEntered(drop) == .move)
        print("OK · título, centro de la portada, ventana, scroll y animación reversible")
        precondition(grid.prepareForDragOperation(drop))
        precondition(grid.performDragOperation(drop))
        wait { !m.transferring && !m.busy && !m.searching && m.matches.count == 951 }
        precondition(m.operations.first?.members?.count == 3)
        let indexedPaths = Set(m.visibleIndex.map(\.path))
        for move in m.operations[0].members! {
            precondition(!indexedPaths.contains(move.old) && indexedPaths.contains(move.new))
        }
        m.undo(m.operations[0])
        wait { !m.transferring && !m.busy && !m.searching && m.matches.count == 954 }
        m.showGrid = false
        wait { m.table?.numberOfRows == 954 }
        let table = m.table!
        checkActions(table,table.convert(NSPoint(x:38,y:56*3+28),to:nil),row:3)
        print("OK · vista rápida e información en lista")
        m.selectResults(m.photoIndexes)
        precondition(m.selection.count == 952 && m.selection.allSatisfy{$0.kind == .image})
        click(table.convert(NSPoint(x:38,y:56*2+28),to:nil))
        precondition(table.selectedRowIndexes == [2], "Icono de lista")
        click(table.convert(NSPoint(x:84,y:56*3+23),to:nil), .command)
        precondition(table.selectedRowIndexes == [2,3], "Nombre en lista")
        drop.draggingLocation = table.convert(NSPoint(x:40,y:25),to:nil)
        precondition(drop.source.draggingItems(m.selection,frame:frame).count == 2)
        let rowIcon=table.view(atColumn:0,row:0,makeIfNecessary:false)!.subviews.compactMap{$0 as? ThumbnailView}.first!
        drop.draggingLocation=rowIcon.convert(NSPoint(x:rowIcon.bounds.midX,y:rowIcon.bounds.midY),to:nil)
        precondition(table.draggingEntered(drop) == .move)
        wait {rowIcon.opening>0.85}
        rowIcon.displayIfNeeded()
        precondition(table.prepareForDragOperation(drop))
        precondition(table.performDragOperation(drop))
        wait { !m.transferring && !m.busy && !m.searching && m.matches.count == 952 }
        m.undo(m.operations[0])
        wait { !m.transferring && !m.busy && !m.searching && m.matches.count == 954 }
        print("OK · soltar en carpetas, lista y cuadrícula")
        m.showGrid = true
        m.kind = .image
        wait { !m.searching && m.matches.count == 952 && m.grid?.revision == m.revision }
        precondition(m.destinations.map(\.name) == ["iPhone 6s"])
        let before = ProcessInfo.processInfo.systemUptime
        m.selectAllResults()
        w.contentView!.displayIfNeeded()
        print("Seleccionar 952 y dibujar (ms)", (ProcessInfo.processInfo.systemUptime-before)*1000)
        precondition(m.selection.count == 952 && m.selection.allSatisfy{$0.kind == .image})
        wait { m.selectionInfo.count == 952 }
        m.transfer(m.selection.map(\.url),to:m.destinations[0].url,move:true)
        wait { !m.transferring && !m.busy && !m.searching && m.matches.isEmpty }
        let contents = try fm.contentsOfDirectory(atPath:destination.path)
        let preserved = try Data(contentsOf:existing)
        precondition(contents.count == 953 && contents.contains("Foto 0 2.png") && preserved == Data([1]))
        precondition(fm.fileExists(atPath:video.path) && m.operations.count == 1)
        let decoded = try JSONDecoder().decode([OperationRecord].self,from:JSONEncoder().encode(m.operations))
        precondition(decoded.first?.members?.count == 952)
        m.undo(decoded[0])
        wait { !m.transferring && !m.busy && !m.searching && m.matches.count == 952 }
        let left = try fm.contentsOfDirectory(atPath:destination.path)
        precondition(left == ["Foto 0.png"] && m.operations.isEmpty)
        let file = m.matches[0].url
        let group = Files.transfer([destination, file, file, existing], to:destination, move:true)
        precondition(group.completed == 1 && group.skipped == 3 && group.failures == 0)
        try Data([8]).write(to:file)
        let conflict = Files.undoGroup(group.records[0])
        precondition(conflict.failures == 1 && conflict.records.count == 1)
        let nested = Files.transfer([root], to:destination, move:true)
        precondition(nested.failures == 1 && nested.completed == 0)
        print("OK · 952 fotos trasladadas y restauradas. Vídeo, destino y nombres repetidos protegidos.")
        let parent = fixture.appendingPathComponent("Carpetas",isDirectory:true)
        let a = parent.appendingPathComponent("A",isDirectory:true)
        let b = parent.appendingPathComponent("B",isDirectory:true)
        let c = parent.appendingPathComponent("C",isDirectory:true)
        let favorite = fixture.appendingPathComponent("Carpeta favorita",isDirectory:true)
        try fm.createDirectory(at:a.appendingPathComponent("Interior",isDirectory:true),withIntermediateDirectories:true)
        for folder in [b,c,favorite] { try fm.createDirectory(at:folder,withIntermediateDirectories:true) }
        let piece = Data([37,53])
        try piece.write(to:a.appendingPathComponent("Interior/Contenido.txt"))
        try piece.write(to:b.appendingPathComponent("Otro.txt"))
        m.favorites = [favorite.path]
        m.navigate(parent)
        wait { !m.busy && !m.searching && m.matches.map(\.name) == ["A","B","C"] }
        let content = w.contentView!
        func sidebarTarget(_ view: NSView, folder: URL) -> NSView? {
            if view.identifier?.rawValue == folder.path && view is SidebarDestinationView { return view }
            return view.subviews.lazy.compactMap { sidebarTarget($0,folder:folder) }.first
        }
        precondition(sidebarTarget(content,folder:Place.shortcuts[1].url) != nil)
        for mode in ["Cuadrícula","Lista","Barra lateral"] {
            m.showGrid = mode != "Lista"
            wait {
                m.showGrid ? m.grid?.item(at: IndexPath(item:2,section:0)) != nil :
                             m.table?.numberOfRows == 3
            }
            m.selectResults([0,1])
            precondition(m.selection.map(\.name) == ["A","B"])
            let target: NSView
            let folder: URL
            if mode == "Cuadrícula" {
                let current = m.grid!
                let tile = current.item(at: IndexPath(item:2,section:0))!
                target = current
                folder = c
                drop.draggingLocation = current.convert(NSPoint(x:tile.view.frame.midX,y:tile.view.frame.midY),to:nil)
            } else if mode == "Lista" {
                let current = m.table!
                let row = current.rect(ofRow:2)
                target = current
                folder = c
                drop.draggingLocation = current.convert(NSPoint(x:row.midX,y:row.midY),to:nil)
            } else {
                content.layoutSubtreeIfNeeded()
                let sidebar = sidebarTarget(content,folder:favorite)!
                let visible = sidebar.bounds.intersection(sidebar.visibleRect)
                precondition(sidebar.window === w && !visible.isEmpty)
                target = sidebar
                folder = favorite
                drop.draggingLocation = sidebar.convert(NSPoint(x:visible.midX,y:visible.midY),to:nil)
            }
            let payload = drop.source.draggingItems(m.selection,frame:frame)
            precondition(payload.count == 2 && payload.allSatisfy{ item in
                (item.item as? NSURL)?.writableTypes(for:drop.draggingPasteboard).contains(.fileURL) == true
            })
            precondition(!drop.source.canDrop(to:a.appendingPathComponent("Interior")))
            precondition(!drop.source.canDrop(to:Place.mac))
            precondition(!drop.source.canDrop(to:parent))
            precondition(drop.source.canDrop(to:folder), "No admite las dos carpetas en " + folder.path)
            if mode == "Barra lateral" {
                let window = w as! ExplorerWindow
                precondition(window.sidebarDestination(at:drop.draggingLocation) === target)
                precondition(window.draggingEntered(drop) == .move)
                precondition(window.prepareForDragOperation(drop))
                precondition(window.performDragOperation(drop))
            } else {
                let point = content.convert(drop.draggingLocation,from:nil)
                var hit = content.hitTest(point)
                while let view = hit, view !== target { hit = view.superview }
                precondition(hit === target, "La ventana debe alcanzar el destino de " + mode)
                precondition(target.draggingEntered(drop) == .move, mode)
                precondition(target.prepareForDragOperation(drop))
                precondition(target.performDragOperation(drop))
            }
            wait { !m.transferring && !m.busy && !m.searching && m.matches.count == 1 }
            let restoredA = try Data(contentsOf:folder.appendingPathComponent("A/Interior/Contenido.txt"))
            let restoredB = try Data(contentsOf:folder.appendingPathComponent("B/Otro.txt"))
            precondition(restoredA == piece && restoredB == piece)
            precondition(!fm.fileExists(atPath:a.path) && !fm.fileExists(atPath:b.path))
            m.undo(m.operations[0])
            wait { !m.transferring && !m.busy && !m.searching && m.matches.count == 3 }
            precondition(fm.fileExists(atPath:b.appendingPathComponent("Otro.txt").path))
            print("OK · dos carpetas trasladadas juntas y deshechas en \(mode)")
        }
        m.showGrid=false
        m.style.delay=0.3
        wait {m.table?.numberOfRows==3 && !m.searching}
        m.selectResults([0,1])
        let source=m.table!
        let over=source.rect(ofRow:2)
        drop.draggingLocation=source.convert(NSPoint(x:over.midX,y:over.midY),to:nil)
        _=drop.source.draggingItems(m.selection,frame:frame)
        precondition(source.draggingEntered(drop) == .move)
        source.draggingExited(drop)
        RunLoop.main.run(until:Date().addingTimeInterval(0.35))
        precondition(m.root?.path==parent.path)
        precondition(source.draggingEntered(drop) == .move)
        wait {m.root?.path==c.path && !m.searching && !m.busy}
        let springTarget=m.table!.enclosingScrollView as! PaneScrollView
        precondition(springTarget.draggingEntered(drop) == .move)
        precondition(springTarget.performDragOperation(drop))
        wait {!m.transferring && !m.busy && !m.searching && m.matches.count==2}
        precondition(fm.fileExists(atPath:c.appendingPathComponent("A/Interior/Contenido.txt").path))
        m.undo(m.operations[0])
        wait {!m.transferring && !m.busy && !m.searching && m.matches.isEmpty}
        m.goBack()
        wait {!m.busy && !m.searching && m.matches.count==3 && m.table?.numberOfRows==3}
        m.selectResults([0,1])
        m.toggleSplit(at:favorite)
        let second=m.second!
        wait {second.table?.window === w && m.table?.window === w && !second.searching && !second.busy}
        precondition(m.selection.map(\.name)==["A","B"])
        let scroll=second.table!.enclosingScrollView as! PaneScrollView
        _=drop.source.draggingItems(m.selection,frame:frame)
        drop.draggingLocation=scroll.convert(NSPoint(x:scroll.bounds.midX,y:scroll.bounds.midY),to:nil)
        precondition(scroll.draggingEntered(drop) == .move)
        precondition(scroll.performDragOperation(drop))
        wait {!m.transferring && !m.busy && !m.searching && m.matches.count==1 && second.matches.count==2}
        precondition(second.operations.isEmpty && m.operations.first?.members?.count==2)
        m.undo(m.operations[0])
        wait {!m.transferring && !m.busy && !m.searching && m.matches.count==3 && second.matches.isEmpty}
        print("OK · cancelar pausa, abrir al mantener, destino vacío, selección entre paneles e historial común")
        m.setPaneCount(3)
        let third=m.peers[1]
        third.navigate(c)
        wait {third.table?.window === w && !third.busy && !third.searching && third.matches.isEmpty}
        precondition(second.root?.path==favorite.path && m.root?.path==parent.path)
        third.activatePane()
        m.setPaneCount(4)
        let fourth=m.peers[2]
        fourth.navigate(a)
        wait {m.panes.allSatisfy{$0.table?.window === w && !$0.searching && !$0.busy} && fourth.matches.count==1}
        precondition(m.activePane === third)
        let areas=m.panes.map{$0.table!.enclosingScrollView!}.map{$0.convert($0.bounds,to:nil)}
        for i in areas.indices {
            precondition(areas[i].width>150 && areas[i].height>60)
            for j in areas.indices where j<i {precondition(!areas[i].intersects(areas[j]))}
        }
        let window=w as! ExplorerWindow
        _=drop.source.draggingItems(fourth.matches,frame:frame)
        drop.draggingLocation=NSPoint(x:areas[2].midX,y:areas[2].midY)
        precondition(window.draggingEntered(drop) == .move)
        precondition(window.performDragOperation(drop))
        wait {!m.transferring && third.matches.count==1 && fourth.matches.isEmpty}
        precondition(fm.fileExists(atPath:c.appendingPathComponent("Interior/Contenido.txt").path))
        m.undo(m.operations[0])
        wait {!m.transferring && third.matches.isEmpty && fourth.matches.count==1}
        m.closePane(second)
        m.style.stacked=true
        wait {m.panes.count==3 && m.panes.allSatisfy{$0.table?.window === w}}
        precondition(m.activePane === third && fourth.paneNumber==3 && fourth.root?.path==a.path)
        m.closePane(third)
        precondition(m.activePane === m && m.second === fourth)
        m.setPaneCount(1)
        precondition(m.peers.isEmpty && m.root?.path==parent.path)
        print("OK · 3 y 4 paneles, rutas independientes, traslado 4 → 3, deshacer y cierre individual")
        m.forget()
        w.orderOut(nil)
        withExtendedLifetime(controller){}
    }
}
