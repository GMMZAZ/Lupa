import AppKit

// Select on mouse-down. A click inside a group only collapses the group on
// mouse-up, so dragging any of the selected files carries the whole selection.
final class FileDrag: NSObject, NSDraggingSource {
    private var start: NSPoint?
    private weak var startPane:Model?
    private var commonParent:String?
    func acceptsBackground(_ model:Model)->Bool {
        model === springPane || (startPane != nil && startPane !== model) || (startPane == nil && model.owner != nil)
    }
    private var springOrigin:NSPoint?
    private weak var springPane:Model?

    func hasOpened(_ model:Model,at point:NSPoint) -> Bool {
        guard springPane === model,let origin=springOrigin else {return false}
        if hypot(point.x-origin.x,point.y-origin.y)>7 {springOrigin=nil;return false}
        return true
    }
    func open(_ url:URL,in model:Model,at point:NSPoint) {
        guard canDrop(to:url),!sourcePaths.contains(url.path),!model.workspace.transferring else {return}
        springOrigin=point
        springPane=model
        model.navigate(url)
    }
    private var collapse: Int?
    private var deselect: Int?
    private var anchor: Int?
    private(set) var files = [URL]()
    private var sourcePaths = Set<String>()

    func reset() { start = nil; collapse = nil; deselect = nil; anchor = nil }

    func press(_ event: NSEvent, index: Int, selected: IndexSet) -> IndexSet {
        start = event.locationInWindow
        collapse = nil
        deselect = nil
        let extend = event.modifierFlags.contains(.command)
        var result = selected
        if event.modifierFlags.contains(.shift) {
            let from = anchor ?? selected.first ?? index
            if !extend { result.removeAll() }
            result.insert(integersIn: min(from, index)...max(from, index))
        } else {
            anchor = index
            if extend {
                if result.contains(index) { deselect = index }
                else { result.insert(index) }
            } else if selected.contains(index) && selected.count > 1 {
                collapse = index
            } else { result = [index] }
        }
        return result
    }

    func release(_ selection: IndexSet) -> IndexSet? {
        defer { start = nil; collapse = nil; deselect = nil }
        if let collapse { return [collapse] }
        if let deselect {
            var remaining = selection
            remaining.remove(deselect)
            return remaining
        }
        return nil
    }

    func drag(_ event: NSEvent, in view: NSView, items: @autoclosure () -> [Entry], hidden: Bool) {
        guard let start, hypot(start.x-event.locationInWindow.x, start.y-event.locationInWindow.y) >= 4 else { return }
        self.start = nil
        collapse = nil
        deselect = nil
        let entries = items()
        guard !entries.isEmpty else { return }
        let point = view.convert(event.locationInWindow, from: nil)
        let frame = NSRect(x: point.x-20, y: point.y-20, width: 40, height: 40)
        let payload = draggingItems(entries, frame: frame, hidden: hidden)
        startPane = (view as? FileCollection)?.model ?? (view as? ResultsTable)?.model
        let session = view.beginDraggingSession(with: payload, event: event, source: self)
        session.draggingFormation = .pile
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    func draggingItems(_ entries: [Entry], frame: NSRect, hidden: Bool = false) -> [NSDraggingItem] {
        guard let first = entries.first else { return [] }
        let icon = ThumbnailView.dragIcon(for: first, hidden: hidden)
        springPane=nil;springOrigin=nil
        files = entries.map(\.url)
        let parent=first.parent
        commonParent=entries.allSatisfy{$0.parent==parent} ? parent:nil
        sourcePaths = Set(files.map { $0.standardizedFileURL.path })
        return files.enumerated().map { index, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            // AppKit still needs a representation for each item in a group.
            let contents = index == 0 ? icon : Self.invisible
            item.setDraggingFrame(frame, contents: contents)
            return item
        }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : .copy
    }
    // Keep the entire selection in the payload while drawing only its first icon.
    private static let invisible = NSImage(size: NSSize(width: 1, height: 1), flipped: false) { _ in true }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        springPane=nil;springOrigin=nil
        startPane=nil;commonParent=nil
        files = []
        sourcePaths.removeAll()
    }

    func canDrop(to folder: URL) -> Bool {
        guard folder.isFileURL, !files.isEmpty else { return false }
        let destination = folder.standardizedFileURL
        if destination.path==commonParent {return false}
        var ancestor = destination.deletingLastPathComponent().path
        while !ancestor.isEmpty && ancestor != "/" {
            if sourcePaths.contains(ancestor) { return false }
            ancestor = (ancestor as NSString).deletingLastPathComponent
        }
        // Select All may include the destination itself.
        return files.contains { file in
            file.standardizedFileURL.path != destination.path &&
            file.deletingLastPathComponent().standardizedFileURL.path != destination.path
        }
    }
}
