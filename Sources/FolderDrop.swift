import AppKit
import SwiftUI

struct FolderDropLocation {
    let url: URL
    let frame: NSRect
    var isBackground = false
    var icon:ThumbnailView? = nil
}

// Route internal moves to the folder under the pointer. The drag image and
// pasteboard remain native AppKit so files can also be dragged to other apps.
final class FolderDrop {
    private let outline = DropOutline()
    private weak var activeIcon:ThumbnailView?
    private func highlight(_ icon:ThumbnailView?) {
        if activeIcon !== icon {activeIcon?.openLid(false);activeIcon=icon}
        icon?.openLid(true)
    }
    private var lastScroll = 0.0
    private var hover: URL?
    private var timer: Timer?
    private var position=NSPoint.zero

    func background(_ info:NSDraggingInfo,in view:NSView,model:Model?) -> FolderDropLocation? {
        guard let model,let url=model.root,url.isFileURL,let drag=info.draggingSource as? FileDrag,
              drag.acceptsBackground(model),drag.canDrop(to:url),view.visibleRect.contains(view.convert(info.draggingLocation,from:nil)) else {return nil}
        return FolderDropLocation(url:url,frame:view.visibleRect,isBackground:true)
    }

    private func schedule(_ info:NSDraggingInfo,model:Model?,location:FolderDropLocation) {
        guard let model,model.style.spring,!location.isBackground,let drag=info.draggingSource as? FileDrag else {
            cancelHover();return
        }
        let point=info.draggingLocation
        if hover==location.url, hypot(position.x-point.x,position.y-point.y)<7 {return}
        cancelHover()
        position=point
        hover=location.url
        let tick=Timer(timeInterval:model.style.delay,repeats:false) { [weak self,weak model,weak drag] _ in
            guard let self,let model,let drag,self.hover==location.url else {return}
            self.clear()
            drag.open(location.url,in:model,at:point)
        }
        timer=tick
        RunLoop.main.add(tick,forMode:.common)
    }

    private func cancelHover() {
        hover=nil
        timer?.invalidate()
        timer=nil
    }

    func scroll(_ info: NSDraggingInfo, in view: NSView) {
        guard info.draggingSource is FileDrag, let scroll = view.enclosingScrollView else { return }
        let clip = scroll.contentView
        let point = clip.convert(info.draggingLocation,from:nil)
        let bounds = clip.bounds
        guard bounds.contains(point) else { return }
        let delta: CGFloat
        if point.y < bounds.minY + 18 { delta = -16 }
        else if point.y > bounds.maxY - 18 { delta = 16 }
        else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastScroll >= 0.065 else { return }
        lastScroll = now
        let target = clip.constrainBoundsRect(bounds.offsetBy(dx:0,dy:delta)).origin
        clip.scroll(to:target)
        scroll.reflectScrolledClipView(clip)
    }

    func update(_ info: NSDraggingInfo, in view: NSView, model: Model?,
                location: FolderDropLocation?) -> NSDragOperation {
        guard let location, source(info, model: model, to: location.url) != nil else {
            clear()
            return []
        }
        let visible = location.frame.intersection(view.bounds).intersection(view.visibleRect)
        guard !visible.isEmpty else { clear(); return [] }
        if !(view is SidebarDestinationView) { schedule(info,model:model,location:location) }
        highlight(location.icon)
        outline.frame = visible.insetBy(dx: 2, dy: 1)
        if outline.superview !== view { view.addSubview(outline, positioned: .above, relativeTo: nil) }
        return .move
    }

    func clear() { highlight(nil);cancelHover();outline.removeFromSuperview() }

    func perform(_ info: NSDraggingInfo, model: Model?, location: FolderDropLocation?) -> Bool {
        clear()
        guard let model, let location, let source = source(info, model: model, to: location.url) else { return false }
        model.transfer(source.files, to: location.url, move: true)
        return true
    }

    private func source(_ info: NSDraggingInfo, model: Model?, to folder: URL) -> FileDrag? {
        guard model?.workspace.transferring == false, info.draggingSourceOperationMask.contains(.move),
              let source = info.draggingSource as? FileDrag, source.canDrop(to: folder) else { return nil }
        return source
    }
}

private final class DropOutline: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        let color = NSColor.lupaBlue
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        color.withAlphaComponent(0.13).setFill()
        box.fill()
        color.setStroke()
        box.lineWidth = 2
        box.stroke()
    }
}

struct SidebarFolder<Content: View>: NSViewRepresentable {
    let model: Model
    let folder: URL
    let content: Content

    func makeNSView(context: Context) -> SidebarDropView<Content> {
        SidebarDropView(rootView: content)
    }

    func updateNSView(_ view: SidebarDropView<Content>, context: Context) {
        view.rootView = content
        view.folder = folder
        view.model = model
        view.identifier = NSUserInterfaceItemIdentifier(folder.path)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SidebarDropView<Content>, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 160, height: 28)
    }
}

final class SidebarDropView<Content: View>: SidebarDestinationView {
    private let host: NSHostingView<Content>
    var rootView: Content {
        get { host.rootView }
        set { host.rootView = newValue }
    }

    init(rootView: Content) {
        host = NSHostingView(rootView: rootView)
        super.init(frame: .zero)
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width,.height]
        addSubview(host)
    }

    required init?(coder: NSCoder) { nil }
}

class SidebarDestinationView: NSView {
    weak var model: Model?
    var folder: URL?
    private let drop = FolderDrop()

    func containsDropPoint(_ location: NSPoint) -> Bool {
        bounds.intersection(visibleRect).contains(convert(location, from: nil))
    }

    private func target(_ info: NSDraggingInfo) -> FolderDropLocation? {
        guard let folder, containsDropPoint(info.draggingLocation) else { return nil }
        return FolderDropLocation(url: folder, frame: bounds)
    }

    func updateDrop(_ info: NSDraggingInfo) -> NSDragOperation {
        drop.update(info, in: self, model: model, location: target(info))
    }

    func clearDrop() { drop.clear() }

    func performDrop(_ info: NSDraggingInfo) -> Bool {
        drop.perform(info, model: model, location: target(info))
    }
}

// NSCollectionView can have zero height in an empty directory.
final class PaneScrollView:NSScrollView {
    weak var pane:Model?
    private let drop=FolderDrop()
    override init(frame:NSRect) {
        super.init(frame:frame)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder:NSCoder){nil}
    // AppKit sometimes delivers a drag to the scroll view instead of its
    // document. Use the same target for hover, validation and release.
    private weak var routed:NSView?
    private func browser(_ sender:NSDraggingInfo)->NSView? {
        guard let doc=documentView, doc.visibleRect.contains(doc.convert(sender.draggingLocation,from:nil)) else {return nil}
        return doc
    }
    override func wantsPeriodicDraggingUpdates()->Bool {true}
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation {draggingUpdated(sender)}
    override func draggingUpdated(_ sender:NSDraggingInfo)->NSDragOperation {
        let doc=browser(sender)
        if routed !== doc {routed?.draggingExited(sender);routed=doc;drop.clear()}
        if let doc {return doc.draggingUpdated(sender)}
        return drop.update(sender,in:self,model:pane,location:drop.background(sender,in:self,model:pane))
    }
    override func draggingExited(_ sender:NSDraggingInfo?) {routed?.draggingExited(sender);routed=nil;drop.clear()}
    override func prepareForDragOperation(_ sender:NSDraggingInfo)->Bool {draggingUpdated(sender) == .move}
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
        defer {draggingExited(sender)}
        if let doc=browser(sender) {return doc.performDragOperation(sender)}
        return drop.perform(sender,model:pane,location:drop.background(sender,in:self,model:pane))
    }
    override func concludeDragOperation(_ sender:NSDraggingInfo?) {draggingExited(sender)}
}
