import SwiftUI

struct SidebarDivider:NSViewRepresentable {
    let model:Model
    let limit:CGFloat
    func makeNSView(context:Context)->ResizeHandle { ResizeHandle() }
    func updateNSView(_ view:ResizeHandle, context:Context) {
        view.model=model
        model.handle=view
        view.limit=limit
        view.toolTip="Arrastra para cambiar el ancho. Doble clic para restablecer."
    }
}

final class ResizeHandle:NSView {
    weak var model:Model?
    var limit:CGFloat=430
    private var offset:CGFloat=0
    override var mouseDownCanMoveWindow:Bool {false}
    override func resetCursorRects(){addCursorRect(bounds,cursor:.resizeLeftRight)}
    override func draw(_ dirtyRect:NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x:4,y:0,width:1,height:bounds.height).fill()
        NSColor.secondaryLabelColor.withAlphaComponent(0.5).setFill()
        NSBezierPath(roundedRect:NSRect(x:3,y:bounds.midY-14,width:3,height:28),xRadius:1.5,yRadius:1.5).fill()
    }
    override func mouseDown(with event:NSEvent) {
        if event.clickCount==2 {model?.sidebarWidth=198}
        offset=event.locationInWindow.x-min(limit,model?.sidebarWidth ?? 198)
    }
    override func mouseDragged(with event:NSEvent) {
        model?.sidebarWidth=min(limit,max(160,event.locationInWindow.x-offset))
    }
    override func mouseUp(with event:NSEvent) {
        if let model {model.defaults?.set(model.sidebarWidth,forKey:"sidebarWidth")}
    }
}

struct FilesGrid:NSViewRepresentable {
    @ObservedObject var model:Model
    func makeNSView(context:Context)->NSScrollView {
        let scroll=PaneScrollView()
        scroll.pane=model
        scroll.drawsBackground=false
        scroll.hasVerticalScroller=true
        scroll.autohidesScrollers=true
        let grid=FileCollection()
        grid.frame=scroll.contentView.bounds
        grid.autoresizingMask=[.width]
        let layout=NSCollectionViewFlowLayout()
        layout.itemSize=NSSize(width:118,height:144)
        layout.sectionInset=NSEdgeInsets(top:16,left:16,bottom:16,right:16)
        layout.minimumInteritemSpacing=12
        layout.minimumLineSpacing=12
        grid.collectionViewLayout=layout
        grid.backgroundColors=[.clear]
        grid.isSelectable=true
        grid.allowsMultipleSelection=true
        grid.allowsEmptySelection=true
        grid.registerForDraggedTypes([.fileURL])
        grid.register(TileItem.self,forItemWithIdentifier:FileCollection.cell)
        grid.dataSource=grid
        grid.delegate=grid.listener
        grid.model=model
        model.grid=grid
        scroll.documentView=grid
        return scroll
    }
    func updateNSView(_ scroll:NSScrollView,context:Context) {
        (scroll.documentView as? FileCollection)?.update(model)
    }
}

final class FileCollection:NSCollectionView, NSCollectionViewDataSource {
    let listener=GridDelegate()
    static let cell=NSUserInterfaceItemIdentifier("LupaFile")
    weak var model:Model?
    private var entries=[Entry]()
    private var style:LayoutOptions?
    private var marksVersion = -1
    private(set) var revision = -1
    private let fileDrag = FileDrag()
    private var selectingFiles = false
    var chosen: [Entry] { selectionIndexes.compactMap { entries.indices.contains($0) ? entries[$0] : nil } }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    fileprivate var syncing=false
    var columnCount:Int {max(1,Int((bounds.width-20)/CGFloat((style?.tileWidth ?? 118)+12)))}
    override func hitTest(_ point:NSPoint)->NSView? {super.hitTest(point)==nil ? nil:self}
    override var mouseDownCanMoveWindow:Bool {false}
    func update(_ model:Model) {
        let old=style ?? model.style
        let colorChanged=old.accent != model.style.accent || old.customRGB != model.style.customRGB || old.appearance != model.style.appearance
        let restyle=colorChanged || marksVersion != FolderMarks.shared.revision ||
            old.tileWidth != model.style.tileWidth
        guard revision != model.revision || restyle else { return }
        let delta = !restyle && revision != model.revision && model.rowRefresh?.revision==revision ? model.rowRefresh:nil
        marksVersion=FolderMarks.shared.revision
        style=model.style
        let width=CGFloat(model.style.tileWidth)
        if let layout=collectionViewLayout as? NSCollectionViewFlowLayout,layout.itemSize.width != width {
            layout.itemSize=NSSize(width:width,height:width*0.75+55.5)
            layout.invalidateLayout()
        }
        let indexes=selectionIndexes
        let previous = delta==nil && (model.keepSelection || restyle) ? RowRefresh.paths(indexes,in:entries) : []
        syncing = true
        fileDrag.reset()
        revision = model.revision
        entries = model.matches
        if let delta {
            // Same layout and paths: reconfigure instantiated cells in place.
            // Off-screen cells will read the new snapshot when dequeued.
            for index in delta.changed {
                let path=IndexPath(item:index,section:0)
                if let tile=item(at:path) as? TileItem {
                    tile.configure(entries[index],hidden:model.hidden,width:width)
                }
            }
        } else {reloadData()}
        let recovered=model.recoverSelection()
        let retained = recovered ?? (delta != nil ? indexes : RowRefresh.recover(previous,in:entries))
        let desired:IndexSet=retained.isEmpty && !entries.isEmpty ? [0]:retained
        if delta==nil || desired != selectionIndexes {selectionIndexes=desired}
        if retained.isEmpty { scroll(.zero) }
        else if let first=recovered?.first {
            scrollToItems(at:[IndexPath(item:first,section:0)],scrollPosition:.nearestVerticalEdge)
        }
        syncing = false
        publish()
    }
    fileprivate func publish() {
        model?.selectionInfo.update(model)
    }
    func select(_ indexes: IndexSet) {
        if selectionIndexes != indexes { selectionIndexes = indexes }
        publish()
    }
    // hitTest intentionally routes a tile's descendants to the collection.
    // Use layout frames for targeting, including empty pixels inside the cover.
    fileprivate func tilePath(at point: NSPoint) -> IndexPath? {
        guard visibleRect.contains(point),
              let item = visibleItems().first(where: { $0.view.frame.contains(point) }) else { return nil }
        return indexPath(for: item)
    }
    fileprivate func folder(at path: IndexPath) -> Entry? {
        guard entries.indices.contains(path.item), entries[path.item].kind == .folder else { return nil }
        return entries[path.item]
    }
    func collectionView(_ collectionView:NSCollectionView,numberOfItemsInSection section:Int)->Int {entries.count}
    func collectionView(_ collectionView:NSCollectionView,itemForRepresentedObjectAt path:IndexPath)->NSCollectionViewItem {
        let tile=makeItem(withIdentifier:Self.cell,for:path) as! TileItem
        tile.configure(entries[path.item], hidden: model?.hidden ?? false,width:CGFloat(style?.tileWidth ?? 118))
        return tile
    }
    private var forcePreviewed = false

    override func quickLook(with event: NSEvent) {
        if !forcePreviewed && !previewAt(event.locationInWindow) { super.quickLook(with: event) }
    }

    override func pressureChange(with event: NSEvent) {
        if event.stage == 2 && !forcePreviewed && event.pressureBehavior == .primaryDeepClick {
            forcePreviewed = previewAt(event.locationInWindow)
        } else if !forcePreviewed { super.pressureChange(with: event) }
    }

    private func previewAt(_ location: NSPoint) -> Bool {
        let point = convert(location, from: nil)
        guard let path = tilePath(at: point), entries.indices.contains(path.item) else { return false }
        let entry = entries[path.item]
        if !selectionIndexes.contains(path.item) { select([path.item]) }
        fileDrag.reset()
        selectingFiles = true
        model?.act(.preview, on: entry)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        model?.activatePane()
        forcePreviewed = false
        let point = convert(event.locationInWindow, from: nil)
        guard let path = tilePath(at: point), entries.indices.contains(path.item) else {
            selectingFiles = false
            fileDrag.reset()
            super.mouseDown(with: event)
            publish()
            return
        }
        selectingFiles = true
        window?.makeFirstResponder(self)
        select(fileDrag.press(event, index: path.item, selected: selectionIndexes))
        if event.clickCount == 2 { model?.act(.open, on: entries[path.item]) }
    }
    override func mouseDragged(with event: NSEvent) {
        if selectingFiles { fileDrag.drag(event, in: self, items: chosen, hidden: model?.hidden ?? false) }
        else { super.mouseDragged(with: event) }
    }
    override func mouseUp(with event: NSEvent) {
        forcePreviewed = false
        if selectingFiles {
            selectingFiles = false
            if let selection = fileDrag.release(selectionIndexes) { select(selection) }
        } else { super.mouseUp(with: event) }
    }
    private let folderDrop = FolderDrop()

    private func dropTarget(_ info: NSDraggingInfo) -> FolderDropLocation? {
        let point = convert(info.draggingLocation, from: nil)
        let background=folderDrop.background(info,in:self,model:model)
        if let model,(info.draggingSource as? FileDrag)?.hasOpened(model,at:info.draggingLocation)==true {return background}
        guard visibleRect.contains(point) else {return nil}
        for case let tile as TileItem in visibleItems() {
            let cover=tile.cover.convert(tile.cover.bounds,to:self)
            let frame=tile.view.convert(tile.view.bounds,to:self).union(cover)
            guard frame.contains(point),let path=indexPath(for:tile),let folder=folder(at:path) else {continue}
            return FolderDropLocation(url:folder.url,frame:frame,icon:tile.cover)
        }
        return background
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        folderDrop.scroll(sender, in: self)
        return folderDrop.update(sender, in: self, model: model, location: dropTarget(sender))
    }

    override func wantsPeriodicDraggingUpdates() -> Bool { true }

    override func draggingExited(_ sender: NSDraggingInfo?) { folderDrop.clear() }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        folderDrop.update(sender, in: self, model: model, location: dropTarget(sender)) == .move
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) { folderDrop.clear() }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        folderDrop.perform(sender, model: model, location: dropTarget(sender))
    }

    private var contextItem: Entry?
    override func menu(for event:NSEvent)->NSMenu? {
        model?.activatePane()
        guard let path=tilePath(at:convert(event.locationInWindow,from:nil)) else {return model?.sortMenu()}
        contextItem = entries[path.item]
        if !selectionIndexPaths.contains(path){selectionIndexPaths=[path]}
        publish()
        let menu=NSMenu()
        func add(_ name:String,_ selector:Selector){menu.addItem(withTitle:name,action:selector,keyEquivalent:"").target=self}
        if selectionIndexPaths.count==1 {
            add("Abrir",#selector(openItem))
            add("Vista rápida",#selector(preview))
            add("Mostrar en Finder",#selector(reveal))
            add("Cambiar nombre…",#selector(rename))
        }
        add("Obtener información",#selector(infoContext))
        menu.items.last?.image = NSImage(systemSymbolName:"info.circle",accessibilityDescription:nil)
        add("Copiar",#selector(copyFiles))
        add("Copiar a…",#selector(copyTo))
        model?.appendActions(menu)
        add("Mover a…",#selector(moveFiles))
        add("Mover a la Papelera",#selector(trashFiles))
        return menu
    }
    @objc private func infoContext() { if let contextItem { model?.information?(contextItem) } }
    @objc func openItem(){model?.act(.open)}
    @objc func preview(){model?.act(.preview)}
    @objc func reveal(){model?.act(.reveal)}
    @objc func rename(){if let e=model?.selection.first {model?.nameDialog(e)}}
    @objc func copyFiles(){model?.copyFiles()}
    @objc func copyTo(){if let model {model.transferDialog(model.selection,move:false)}}
    @objc func moveFiles(){if let model {model.transferDialog(model.selection,move:true)}}
    @objc func trashFiles(){if let model {model.trash(model.selection)}}
}

final class GridDelegate:NSObject,NSCollectionViewDelegate {
    private func changed(_ cv:NSCollectionView) {
        if let grid=cv as? FileCollection,!grid.syncing {grid.publish()}
    }
    func collectionView(_ cv:NSCollectionView,didSelectItemsAt paths:Set<IndexPath>){changed(cv)}
    func collectionView(_ cv:NSCollectionView,didDeselectItemsAt paths:Set<IndexPath>){changed(cv)}
}

// NSHostingView can absorb clicks in the narrow divider before AppKit sees them.
final class ExplorerWindow: NSWindow, NSDraggingDestination {
    weak var model:Model?
    private weak var resizing:ResizeHandle?
    private weak var sidebarTarget: SidebarDestinationView?
    private weak var paneTarget:PaneScrollView?
    private func pane(at point:NSPoint)->PaneScrollView? {
        guard let model,model.section == .files,model.sheet == nil else {return nil}
        for pane in model.panes {
            let doc:NSView? = pane.showGrid ? pane.grid:pane.table
            if let scroll=doc?.enclosingScrollView as? PaneScrollView,scroll.window === self,
               !scroll.isHiddenOrHasHiddenAncestor,scroll.visibleRect.contains(scroll.convert(point,from:nil)) {return scroll}
        }
        return nil
    }
    func wantsPeriodicDraggingUpdates()->Bool {true}

    func sidebarDestination(at location: NSPoint) -> SidebarDestinationView? {
        func find(_ view: NSView) -> SidebarDestinationView? {
            guard !view.isHiddenOrHasHiddenAncestor,
                  view.visibleRect.contains(view.convert(location, from: nil)) else { return nil }
            if let destination = view as? SidebarDestinationView {
                return destination.containsDropPoint(location) ? destination : nil
            }
            for child in view.subviews.reversed() {
                if let destination = find(child) { return destination }
            }
            return nil
        }
        // Some SwiftUI sidebar rows are reached through the window rather
        // than via AppKit's view hit test.
        return contentView.flatMap(find)
    }

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let target = sidebarDestination(at: sender.draggingLocation)
        let next=target == nil ? pane(at:sender.draggingLocation):nil
        if paneTarget !== next {paneTarget?.draggingExited(sender);paneTarget=next}
        if sidebarTarget !== target { sidebarTarget?.clearDrop() }
        sidebarTarget = target
        return target?.updateDrop(sender) ?? next?.draggingUpdated(sender) ?? []
    }

    func draggingExited(_ sender: NSDraggingInfo?) {
        paneTarget?.draggingExited(sender);paneTarget=nil
        sidebarTarget?.clearDrop()
        sidebarTarget = nil
    }

    func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { draggingUpdated(sender) == .move }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let accepted = sidebarDestination(at: sender.draggingLocation)?.performDrop(sender) ?? pane(at:sender.draggingLocation)?.performDragOperation(sender) ?? false
        draggingExited(sender)
        return accepted
    }

    func concludeDragOperation(_ sender: NSDraggingInfo?) { draggingExited(sender) }

    override func sendEvent(_ event:NSEvent) {
        switch event.type {
        case .leftMouseDown:
            if let h=model?.handle,h.window===self,h.bounds.contains(h.convert(event.locationInWindow,from:nil)) {
                resizing=h
                h.mouseDown(with:event)
                return
            }
        case .leftMouseDragged:
            if let resizing {resizing.mouseDragged(with:event);return}
        case .leftMouseUp:
            if let h=resizing {resizing=nil;h.mouseUp(with:event);return}
        default:break
        }
        super.sendEvent(event)
    }
}
