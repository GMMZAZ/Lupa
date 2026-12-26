import AppKit
import SwiftUI


struct ResultList: NSViewRepresentable {
    @ObservedObject var model: Model

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = PaneScrollView()
        scroll.pane=model
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let table = ResultsTable()
        table.model = model
        model.table = table
        table.frame = scroll.contentView.bounds
        table.autoresizingMask = [.width]
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Results"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        table.rowHeight = 56
        table.focusRingType = .none
        table.allowsEmptySelection = true
        table.allowsMultipleSelection = true
        table.allowsTypeSelect = false
        table.dataSource = table
        table.delegate = table
        table.registerForDraggedTypes([.fileURL])
        table.setAccessibilityLabel("Resultados de la búsqueda")
        scroll.documentView = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        (scroll.documentView as? ResultsTable)?.update(model)
    }
}

final class ResultsTable: NSTableView, NSTableViewDataSource, NSTableViewDelegate {
    weak var model: Model?
    private var appliedStyle:LayoutOptions?
    private var marksVersion = -1
    private(set) var revision = -1
    private var rows: [Entry] = []
    private var words: [String] = []
    private var contextItem: Entry?
    var chosen: [Entry] {selectedRowIndexes.compactMap{rows.indices.contains($0) ? rows[$0] : nil}}
    func tableViewSelectionDidChange(_ notification: Notification) {
        model?.selectionInfo.update(model)
    }
    var current: Entry? { rows.indices.contains(selectedRow) ? rows[selectedRow] : nil }

    func update(_ model: Model) {
        let old=appliedStyle ?? model.style
        let colorChanged=old.accent != model.style.accent || old.customRGB != model.style.customRGB || old.appearance != model.style.appearance
        let restyle=colorChanged || marksVersion != FolderMarks.shared.revision ||
            old.compact != model.style.compact || old.showDates != model.style.showDates || old.showSizes != model.style.showSizes
        guard revision != model.revision || restyle else { return }
        let nextWords=Query(model.text).words
        let delta = !restyle && revision != model.revision && model.rowRefresh?.revision==revision && words==nextWords ? model.rowRefresh:nil
        marksVersion=FolderMarks.shared.revision
        appliedStyle=model.style
        rowHeight=model.style.compact ? 38 : 56
        revision = model.revision
        fileDrag.reset()
        defer { model.selectionInfo.update(model) }
        let indexes=selectedRowIndexes
        let previous = delta==nil && (model.keepSelection || restyle) ? RowRefresh.paths(indexes,in:rows) : []
        let visible = rows(in: visibleRect)
        let wasVisible = NSLocationInRange(selectedRow, visible)
        rows = model.matches
        words=nextWords
        if let delta {reloadData(forRowIndexes:delta.changed,columnIndexes:[0])}
        else {reloadData()}
        guard !rows.isEmpty else { return }
        let recovered=model.recoverSelection()
        let retained = recovered ?? (delta != nil ? indexes : RowRefresh.recover(previous,in:rows))
        let next = retained.first ?? 0
        let desired:IndexSet=retained.isEmpty ? [next]:retained
        if delta==nil || desired != selectedRowIndexes {selectRowIndexes(desired,byExtendingSelection:false)}
        if retained.isEmpty { scroll(.zero) }
        else if wasVisible || recovered != nil { scrollRowToVisible(next) }
    }

    // Keep Finder-style file drags on the icon and name. The remaining
    // space in each row, and the empty area below, starts a range selection.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is NSButton ? hit : self
    }
    private let fileDrag = FileDrag()
    private var selectingFiles = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var anchor:NSPoint?
    private var initial=IndexSet()
    private var dragged=false
    private let box=SelectionBox()
    override var mouseDownCanMoveWindow:Bool {false}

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
        let index = row(at: point)
        guard visibleRect.contains(point), rows.indices.contains(index), point.x < bounds.width - 54 else { return false }
        let entry = rows[index]
        if !selectedRowIndexes.contains(index) { selectRowIndexes([index], byExtendingSelection: false) }
        anchor = nil
        box.removeFromSuperview()
        initial = []
        fileDrag.reset()
        selectingFiles = true
        model?.act(.preview, on: entry)
        return true
    }

    override func mouseDown(with event:NSEvent) {
        model?.activatePane()
        forcePreviewed = false
        let start=convert(event.locationInWindow,from:nil)
        let index=row(at:start)
        let nameWidth=rows.isEmpty ? 0 : (view(atColumn:0,row:max(0,index),makeIfNecessary:false) as? FileCell)?.titleWidth ?? 140
        let whitespace=index<0 || start.x<18 || (start.x>68+nameWidth && start.x<bounds.width-54)
        window?.makeFirstResponder(self)
        let alreadySelected = index >= 0 && start.x >= 18 && selectedRowIndexes.contains(index) && !event.modifierFlags.contains(.command)
        selectingFiles = rows.indices.contains(index) && (!whitespace || alreadySelected || event.modifierFlags.contains(.shift))
        if selectingFiles {
            let indexes = fileDrag.press(event, index: index, selected: selectedRowIndexes)
            selectRowIndexes(indexes, byExtendingSelection: false)
            if event.clickCount == 2 { model?.act(.open, on: rows[index]) }
            return
        }
        fileDrag.reset()
        anchor=start
        dragged=false
        initial=event.modifierFlags.contains(.command) ? selectedRowIndexes:IndexSet()
        var first=initial
        if index>=0 {
            if first.contains(index){first.remove(index)} else {first.insert(index)}
        }
        selectRowIndexes(first,byExtendingSelection:false)
    }
    override func mouseDragged(with event:NSEvent) {
        if selectingFiles { fileDrag.drag(event, in: self, items: chosen, hidden: model?.hidden ?? false); return }
        guard let start=anchor else {return}
        autoscroll(with:event)
        let end=convert(event.locationInWindow,from:nil)
        guard dragged || hypot(start.x-end.x,start.y-end.y)>3 else {return}
        if !dragged {addSubview(box,positioned:.above,relativeTo:nil);dragged=true}
        let rect=NSRect(x:min(start.x,end.x),y:min(start.y,end.y),
                        width:max(1,abs(end.x-start.x)),height:max(1,abs(end.y-start.y)))
        box.frame=rect.intersection(visibleRect)
        box.needsDisplay=true
        let range=rows(in:rect.intersection(bounds))
        var indexes=initial
        if range.location != NSNotFound && range.length>0 {
            indexes.formSymmetricDifference(IndexSet(integersIn:range.location..<min(NSMaxRange(range),rows.count)))
        }
        selectRowIndexes(indexes,byExtendingSelection:false)
    }
    override func mouseUp(with event:NSEvent) {
        forcePreviewed = false
        if selectingFiles {
            selectingFiles = false
            if let selection = fileDrag.release(selectedRowIndexes) { selectRowIndexes(selection, byExtendingSelection: false) }
            return
        }
        anchor=nil
        box.removeFromSuperview()
        initial=[]
    }

    func move(_ step: Int) {
        guard !rows.isEmpty else { return }
        let next = min(max(selectedRow + step, 0), rows.count - 1)
        selectRowIndexes([next], byExtendingSelection: false)
        scrollRowToVisible(next)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        HighlightRow()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let key = NSUserInterfaceItemIdentifier("FileCell")
        let cell = makeView(withIdentifier: key, owner: self) as? FileCell ?? FileCell(frame: .zero)
        cell.identifier = key
        cell.configure(rows[row], words: words, model: model)
        return cell
    }

    private let folderDrop = FolderDrop()

    private func dropTarget(_ info: NSDraggingInfo) -> FolderDropLocation? {
        let point = convert(info.draggingLocation, from: nil)
        let background=folderDrop.background(info,in:self,model:model)
        if let model,(info.draggingSource as? FileDrag)?.hasOpened(model,at:info.draggingLocation)==true {return background}
        let index = row(at: point)
        guard visibleRect.contains(point), rows.indices.contains(index), rows[index].kind == .folder else { return background }
        let cell=view(atColumn:0,row:index,makeIfNecessary:false) as? FileCell
        return FolderDropLocation(url:rows[index].url,frame:rect(ofRow:index).insetBy(dx:6,dy:0),icon:cell?.icon)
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

    override func menu(for event: NSEvent) -> NSMenu? {
        model?.activatePane()
        let index = row(at: convert(event.locationInWindow, from: nil))
        guard rows.indices.contains(index) else { return model?.sortMenu() }
        if !selectedRowIndexes.contains(index) {selectRowIndexes([index], byExtendingSelection: false)}
        let item = rows[index]
        contextItem = item
        let menu = NSMenu()
        func add(_ title: String, _ symbol: String, _ action: Selector) {
            let option = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            option.target = self
            option.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        add("Abrir", "arrow.up.forward.app", #selector(openContext))
        add("Mostrar en Finder", "folder", #selector(revealContext))
        if item.kind == .folder { add("Buscar en esta carpeta", "magnifyingglass", #selector(scopeContext)) }
        menu.addItem(.separator())
        add("Vista rápida", "eye", #selector(previewContext))
        add("Obtener información", "info.circle", #selector(infoContext))
        add("Copiar ruta", "doc.on.doc", #selector(copyContext))
        if item.kind == .folder {add("Abrir en otra pestaña","plus.square",#selector(tabContext))}
        menu.addItem(.separator())
        if chosen.count==1 {add("Cambiar nombre…","pencil",#selector(renameContext))}
        add("Copiar","doc.on.doc",#selector(copyFiles))
        add("Copiar a…","folder.badge.plus",#selector(copyTo))
        model?.appendActions(menu)
        add("Mover a…","folder",#selector(moveTo))
        if chosen.allSatisfy({$0.kind == .image}) {
            add("Convertir a JPG","photo",#selector(jpg))
            add("Convertir a PNG","photo",#selector(png))
            add("Convertir a PDF","doc",#selector(pdf))
        }
        menu.addItem(.separator())
        add("Mover a la Papelera","trash",#selector(trashContext))
        return menu
    }

    @objc private func infoContext() { if let contextItem { model?.information?(contextItem) } }
    @objc private func copyFiles(){model?.copyFiles()}
    @objc private func jpg(){model?.runCommand?(.convert("jpg"))}
    @objc private func png(){model?.runCommand?(.convert("png"))}
    @objc private func pdf(){model?.runCommand?(.convert("pdf"))}
    @objc private func copyTo(){model?.transferDialog(chosen,move:false)}
    @objc private func moveTo(){model?.transferDialog(chosen,move:true)}
    @objc private func tabContext(){if let item=contextItem {model?.newTab(item.url)}}
    @objc private func renameContext(){model?.nameDialog(contextItem)}
    @objc private func trashContext(){model?.trash(chosen)}
    @objc private func openContext() { model?.act(.open, on: contextItem) }
    @objc private func revealContext() { model?.act(.reveal, on: contextItem) }
    @objc private func scopeContext() { model?.act(.scope, on: contextItem) }
    @objc private func previewContext() { model?.act(.preview, on: contextItem) }
    @objc private func copyContext() { model?.act(.copyPath, on: contextItem) }
}

private final class HighlightRow: NSTableRowView {
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.lupaBlue.withAlphaComponent(0.13).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 1), xRadius: 9, yRadius: 9).fill()
    }
}

private final class FileCell: NSTableCellView {
    let icon = ThumbnailView()
    var titleWidth:CGFloat {min(name.frame.width,name.intrinsicContentSize.width+8)}
    private let name = NSTextField(labelWithString: "")
    private let path = NSTextField(labelWithString: "")
    private let size = NSTextField(labelWithString: "")
    private let date = NSTextField(labelWithString: "")
    private let reveal = NSButton()
    private weak var model: Model?
    private var entry: Entry?

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateStyle = .medium
        f.doesRelativeDateFormatting = true
        f.timeStyle = .short
        return f
    }()

    override init(frame: NSRect) {
        super.init(frame: frame)
        for label in [name, path, date, size] {
            label.font = .systemFont(ofSize: 12)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingMiddle
            label.maximumNumberOfLines = 1
            addSubview(label)
        }
        name.font = .systemFont(ofSize: 14, weight: .medium)
        name.textColor = .labelColor
        date.alignment = .right
        size.alignment = .right
        icon.imageScaling = .scaleProportionallyUpOrDown
        addSubview(icon)
        reveal.image = NSImage(systemSymbolName: "folder", accessibilityDescription: "Mostrar en Finder")
        reveal.isBordered = false
        reveal.contentTintColor = .secondaryLabelColor
        reveal.toolTip = "Mostrar en Finder (⌘↩)"
        reveal.target = self
        reveal.action = #selector(revealFile)
        reveal.refusesFirstResponder = true
        addSubview(reveal)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let w = bounds.width
        let compact = model?.style.compact == true
        let top: CGFloat = compact ? 10 : (isFlipped ? 8 : 29)
        let bottom: CGFloat = isFlipped ? 29 : 10
        icon.frame = NSRect(x: 22, y: 11, width: 34, height: 34)
        reveal.frame = NSRect(x: w - 47, y: 15, width: 26, height: 26)
        date.frame = NSRect(x: w - 222, y: 19, width: 156, height: 17)
        size.frame = NSRect(x: w - 316, y: 19, width: 84, height: 17)
        date.isHidden = w < 535 || model?.style.showDates == false
        size.isHidden = w < 770 || model?.style.showSizes == false
        path.isHidden=compact
        if date.isHidden {size.frame.origin.x=w-146}
        if compact {
            icon.frame=NSRect(x:27,y:6,width:26,height:26)
            date.frame.origin.y=10
            size.frame.origin.y=10
            reveal.frame.origin.y=6
        }
        let width = max(50, w - 126 - (date.isHidden ? 0 : 172) - (size.isHidden ? 0 : 92))
        name.frame = NSRect(x: 68, y: top, width: width, height: 19)
        path.frame = NSRect(x: 68, y: bottom, width: width, height: 17)
    }

    @objc private func revealFile() { model?.act(.reveal, on: entry) }

    func configure(_ item: Entry, words: [String], model: Model?) {
        self.model = model
        needsLayout=true
        entry = item
        let title = NSMutableAttributedString(string: item.name, attributes: [
            .font: name.font!, .foregroundColor: NSColor.labelColor
        ])
        for word in words {
            if let range = item.name.range(of: word, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) {
                title.addAttribute(.foregroundColor, value: NSColor.lupaBlue, range: NSRange(range, in: item.name))
            }
        }
        let parent = item.parent
        if model?.virtual == true && item.passage != nil {
            let folder=Place.title(item.url.deletingLastPathComponent())
            title.append(NSAttributedString(string:"   ·   "+folder,attributes:[
                .foregroundColor:NSColor.secondaryLabelColor,.font:NSFont.systemFont(ofSize:12)]))
        }
        name.attributedStringValue = title
        if let root = model?.root, parent == root.path || parent.hasPrefix(root.path + "/") {
            let components = parent.dropFirst(root.path.count).split(separator: "/").map(String.init)
            path.stringValue = ([Place.title(root)] + components).joined(separator: "  ›  ")
        } else {
            path.stringValue = (parent as NSString).abbreviatingWithTildeInPath
        }
        if let passage=item.passage {
            let prefix = passage.page>0 ? "Pág. "+String(passage.page)+"  ·  " : "Texto  ·  "
            let text = prefix + passage.snippet
            let rich=NSMutableAttributedString(string:text,attributes:[.foregroundColor:NSColor.secondaryLabelColor,.font:path.font!])
            rich.addAttribute(.foregroundColor,value:NSColor.lupaBlue,range:NSRange(location:0,length:(prefix as NSString).length))
            for term in passage.matches {
                if let range=text.range(of:term,options:[.caseInsensitive,.diacriticInsensitive]) {
                    rich.addAttributes([.foregroundColor:NSColor.lupaBlue,.font:NSFont.boldSystemFont(ofSize:12)],range:NSRange(range,in:text))
                }
            }
            path.attributedStringValue=rich
            path.lineBreakMode = .byTruncatingTail
            toolTip=item.path+"\n"+text
        } else {
            path.lineBreakMode = .byTruncatingMiddle
            toolTip=item.path
        }
        date.stringValue = item.modified == .distantPast ? "" : Self.formatter.string(from: item.modified)
        size.stringValue = item.bytes.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? ""
        icon.show(item, hidden: model?.hidden ?? false, previews: false)
    }
}

private final class SelectionBox:NSView {
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    override func draw(_ dirtyRect:NSRect) {
        NSColor.lupaBlue.withAlphaComponent(0.13).setFill()
        bounds.fill()
        NSColor.lupaBlue.withAlphaComponent(0.7).setStroke()
        NSBezierPath(rect:bounds.insetBy(dx:0.5,dy:0.5)).stroke()
    }
}
