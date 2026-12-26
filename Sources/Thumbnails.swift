import AppKit
import SwiftUI
import ImageIO
import QuickLookThumbnailing
import UniformTypeIdentifiers

// Shared type icons are immediate placeholders. App bundles and folders get
// individual icons on a background queue, keyed by path and modification date.
enum FileIcon {
    private static let icons = NSCache<NSString, NSImage>()
    static func identity(_ entry: Entry, hidden: Bool) -> NSString {
        "\(entry.kind == .folder ? FolderMarks.shared.revision:0)|\(entry.path)|\(entry.modified.timeIntervalSince1970)|\(entry.bytes ?? -1)|\(entry.kind == .folder ? (hidden ? "all" : "visible") : "file")" as NSString
    }
    // Workspace icons may load a different representation on the first draw
    // at each size. Resolve one Retina bitmap on the worker for both views.
    static func application(at path: String) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: path)
        let size = NSSize(width: 192, height: 192)
        guard let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 192, pixelsHigh: 192,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: pixels) else { return icon }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        icon.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        guard let cgImage = pixels.cgImage else { return icon }
        return NSImage(cgImage: cgImage, size: size)
    }

    static func placeholder(_ entry: Entry) -> NSImage {
        if entry.kind == .folder { return FolderIcon.empty }
        let ext = entry.ext
        let key = ext as NSString
        if let icon = icons.object(forKey: key) { return icon }
        let type = UTType(filenameExtension: ext) ?? .data
        let icon = NSWorkspace.shared.icon(for: type)
        icons.countLimit = 200
        icons.setObject(icon, forKey: key)
        return icon
    }
}

final class ThumbnailView: NSImageView {
    // The enclosing file browser owns file drags, including those over image pixels.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        unregisterDraggedTypes()
        if window == nil {
            resetLid()
            // Detachment may just be a move between AppKit containers. Wait one
            // turn before dropping pending work; a later attachment can resume it.
            DispatchQueue.main.async { [weak self] in
                guard let self,self.window==nil,self.ticket != nil else {return}
                self.cancel()
            }
        } else if key==nil,let (entry,hidden,previews)=configuration {
            show(entry,hidden:hidden,previews:previews)
        }
    }
    private var lidTimer:Timer?
    private(set) var opening:CGFloat=0
    private var targetOpen=false
    private func resetLid() {
        lidTimer?.invalidate()
        lidTimer=nil
        targetOpen=false
        opening=0
        needsDisplay=true
    }
    func openLid(_ open:Bool) {
        guard targetOpen != open else {return}
        targetOpen=open
        lidTimer?.invalidate()
        let from=opening, to:CGFloat=open ? 1:0
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || from==to {
            opening=to;needsDisplay=true;return
        }
        let start=ProcessInfo.processInfo.systemUptime
        let tick=Timer(timeInterval:1.0/60,repeats:true) { [weak self] timer in
            guard let self else {timer.invalidate();return}
            let t=min(1,(ProcessInfo.processInfo.systemUptime-start)/(open ? 0.18:0.13))
            self.opening=from+(to-from)*(1-pow(1-t,3))
            self.needsDisplay=true
            if t>=1 {timer.invalidate();self.lidTimer=nil}
        }
        lidTimer=tick
        RunLoop.main.add(tick,forMode:.common)
    }

    override func draw(_ dirtyRect:NSRect) {
        guard opening>0,let image,let context=NSGraphicsContext.current?.cgContext else {
            super.draw(dirtyRect);return
        }
        let side=min(bounds.width,bounds.height)
        context.saveGState()
        defer {context.restoreGState()}
        context.translateBy(x:bounds.midX,y:bounds.midY)
        context.scaleBy(x:side/100,y:(isFlipped ? -side:side)/100)
        context.translateBy(x:-50,y:-50)
        image.draw(in:NSRect(x:0,y:0,width:100,height:100))
        let lip=FolderIcon.lip, height=lip-6*opening
        context.saveGState()
        context.clip(to:CGRect(x:0,y:height-1,width:100,height:100-height+1))
        NSColor.black.withAlphaComponent(0.14*opening).setFill()
        NSBezierPath(roundedRect:NSRect(x:7,y:21,width:86,height:54),xRadius:5,yRadius:5).fill()
        context.setAlpha(opening)
        FolderIcon.sheet(opening:opening)
        context.restoreGState()
        // Keep the bottom edge anchored while the front tips forward.
        let front=NSRect(x:-1.5*opening,y:0,width:100+3*opening,height:height)
        let crop=NSRect(x:0,y:0,width:image.size.width,height:image.size.height*lip/100)
        image.draw(in:front,from:crop,operation:.sourceOver,fraction:1)
    }

    static func dragIcon(for entry: Entry, hidden: Bool) -> NSImage {
        ThumbnailRequests.shared.cached(FileIcon.identity(entry, hidden: hidden)) ?? FileIcon.placeholder(entry)
    }
    private var ticket: UUID?
    private var key: NSString?
    private var configuration:(Entry,Bool,Bool)?

    deinit {
        if let key,let ticket {
            DispatchQueue.main.async {ThumbnailRequests.shared.unsubscribe(key,ticket)}
        }
    }

    func clearConfiguration() {
        configuration=nil
        cancel()
    }

    func cancel() {
        resetLid()
        if let key,let ticket {ThumbnailRequests.shared.unsubscribe(key,ticket)}
        ticket=nil;key=nil
    }

    func show(_ entry: Entry, hidden: Bool, previews: Bool = true) {
        configuration=(entry,hidden,previews)
        let folder=entry.kind == .folder
        let app = !folder && entry.ext == "app"
        guard folder || app || (previews && [.image,.document,.video].contains(entry.kind)) else {
            cancel();image=FileIcon.placeholder(entry);return
        }
        let identity=FileIcon.identity(entry,hidden:hidden)
        guard identity != key else {return}
        cancel();key=identity
        let requests=ThumbnailRequests.shared
        if let cached=requests.cached(identity) {image=cached;return}
        image=FileIcon.placeholder(entry)
        let id=UUID()
        ticket=id
        requests.subscribe(identity,id:id,entry:entry,hidden:hidden,app:app,visible:{[weak self] in
            guard let self, self.window?.isVisible==true,!self.isHiddenOrHasHiddenAncestor else {return false}
            return !self.visibleRect.isEmpty
        }) {[weak self] result in
            guard let self,self.ticket==id else {return}
            self.ticket=nil
            if let result {self.image=result}
            else if folder {self.image=FolderIcon.unavailable;self.key=nil}
        }
    }
}

// AppKit clients and job bookkeeping stay on main; workers return immutable results.
private final class ThumbnailRequests {
    static let shared=ThumbnailRequests()
    private let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 72 * 1024 * 1024
        cache.countLimit = 900
        return cache
    }()
    func cached(_ key:NSString)->NSImage? {cache.object(forKey:key)}
    private let workers: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 3
        queue.qualityOfService = .utility
        return queue
    }()
    private struct Listener {
        let visible:()->Bool
        let finish:(NSImage?)->Void
    }
    private final class Job {
        let entry:Entry,hidden:Bool,app:Bool,order:Int
        var listeners=[UUID:Listener]()
        var started=false
        var request:QLThumbnailGenerator.Request?
        init(_ entry:Entry,hidden:Bool,app:Bool,order:Int) {
            self.entry=entry;self.hidden=hidden;self.app=app;self.order=order
        }
    }
    private var jobs=[NSString:Job]()
    private var serial=0,running=0
    private var scheduled=false

    func subscribe(_ key:NSString,id:UUID,entry:Entry,hidden:Bool,app:Bool,visible:@escaping()->Bool,finish:@escaping(NSImage?)->Void) {
        let job:Job
        if let current=jobs[key] {job=current}
        else {serial+=1;job=Job(entry,hidden:hidden,app:app,order:serial);jobs[key]=job}
        job.listeners[id]=Listener(visible:visible,finish:finish)
        schedule()
    }

    func unsubscribe(_ key:NSString,_ id:UUID) {
        guard let job=jobs[key] else {return}
        job.listeners.removeValue(forKey:id)
        guard job.listeners.isEmpty else {return}
        if let request=job.request {
            QLThumbnailGenerator.shared.cancel(request)
            jobs.removeValue(forKey:key);running-=1;schedule()
        } else if !job.started {jobs.removeValue(forKey:key)}
        // A running decode will release its slot even if its last view is reused.
    }

    private func schedule() {
        guard !scheduled,running<3 else {return}
        scheduled=true
        DispatchQueue.main.async {
            self.scheduled=false
            while self.running<3 {
                var next:(NSString,Job)?, priority=false
                for (key,job) in self.jobs where !job.started {
                    let visible=job.listeners.values.contains{$0.visible()}
                    if next==nil || (visible && !priority) || (visible==priority && job.order<next!.1.order) {
                        next=(key,job);priority=visible
                    }
                }
                guard let (key,job)=next else {break}
                self.start(key,job)
            }
        }
    }

    private func start(_ identity:NSString,_ job:Job) {
        running+=1;job.started=true
        let entry=job.entry,app=job.app,hidden=job.hidden,folder=entry.kind == .folder
        workers.addOperation {
            autoreleasepool {
            if folder || app {
                let contents = folder ? FolderIcon.hasContents(entry.url, hidden: hidden) : nil
                let custom = app ? FileIcon.application(at: entry.path) : nil
                DispatchQueue.main.async {
                    let icon=custom ?? contents.map{FolderMarks.shared.icon(entry.path,full:$0)}
                    self.finish(identity,job,icon,cost:app ? 192*192*4:1)
                }
                return
            }
            let url = entry.url
            guard let info = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, .isRegularFileKey]),
                  info.isRegularFile == true, info.ubiquitousItemDownloadingStatus != .notDownloaded else {
                DispatchQueue.main.async {self.finish(identity,job,nil)};return
            }
            let pixels = entry.kind == .image ? Self.decode(url) : nil
            DispatchQueue.main.async {
                if let pixels {self.display(pixels,identity,job)}
                else if job.listeners.isEmpty {self.finish(identity,job,nil)}
                else {self.quickLook(url,identity,job)}
            }
            }
        }
    }

    private nonisolated static func decode(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 208
        ] as CFDictionary)
    }

    private func quickLook(_ url: URL, _ identity: NSString,_ job:Job) {
        let query = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 104, height: 78), scale: 2, representationTypes: .thumbnail)
        job.request = query
        QLThumbnailGenerator.shared.generateBestRepresentation(for: query) { result, _ in
            DispatchQueue.main.async {
                if let result {self.display(result.cgImage,identity,job)}
                else {self.finish(identity,job,nil)}
            }
        }
    }

    private func display(_ pixels:CGImage,_ identity:NSString,_ job:Job) {
        guard jobs[identity] === job else {return}
        finish(identity,job,NSImage(cgImage:pixels,size:.zero),cost:pixels.bytesPerRow*pixels.height)
    }

    private func finish(_ key:NSString,_ job:Job,_ image:NSImage?,cost:Int=0) {
        guard jobs[key] === job else {return}
        jobs.removeValue(forKey:key);running-=1
        if let image,!job.listeners.isEmpty {cache.setObject(image,forKey:key,cost:cost)}
        for listener in job.listeners.values {listener.finish(image)}
        schedule()
    }
}

final class TileItem: NSCollectionViewItem {
    let cover = ThumbnailView(frame: NSRect(x: 7, y: 55, width: 104, height: 78))
    private let titleLabel = NSTextField(labelWithString: "")
    private let page = NSTextField(labelWithString: "")

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 118, height: 144))
        view.wantsLayer = true
        view.layer?.cornerRadius = 11
        cover.imageScaling = .scaleProportionallyUpOrDown
        titleLabel.frame = NSRect(x: 4, y: 14, width: 110, height: 35)
        titleLabel.alignment = .center
        titleLabel.font = .systemFont(ofSize: 12.5)
        titleLabel.maximumNumberOfLines = 2
        titleLabel.cell?.wraps = true
        titleLabel.cell?.truncatesLastVisibleLine = true
        page.frame = NSRect(x: 4, y: 3, width: 110, height: 14)
        page.font = .systemFont(ofSize: 11)
        page.textColor = .lupaBlue
        page.alignment = .center
        for child in [cover, titleLabel, page] { view.addSubview(child) }
    }
    override var isSelected: Bool { didSet { paint() } }
    override var highlightState: NSCollectionViewItem.HighlightState { didSet { paint() } }
    private func paint() {
        guard isViewLoaded else { return }
        let drop = highlightState == .asDropTarget
        view.layer?.borderWidth = drop ? 2 : 0
        view.layer?.borderColor = NSColor.lupaBlue.cgColor
        view.layer?.backgroundColor = isSelected || drop ? NSColor.lupaBlue.withAlphaComponent(0.23).cgColor : nil
    }
    override func prepareForReuse() {
        super.prepareForReuse()
        cover.clearConfiguration()
    }
    func configure(_ entry: Entry, hidden: Bool,width:CGFloat=118) {
        cover.frame=NSRect(x:7,y:55,width:width-14,height:width*0.75-10.5)
        titleLabel.frame.size.width=width-8
        page.frame.size.width=width-8
        page.textColor = .lupaBlue
        view.toolTip = entry.path
        view.setAccessibilityLabel(entry.name)
        titleLabel.stringValue = entry.name
        page.stringValue = entry.passage.map { $0.page > 0 ? "Página \($0.page)" : "Texto" } ?? ""
        cover.show(entry, hidden: hidden)
        paint()
    }
}

struct ResultIcon: NSViewRepresentable {
    let entry: Entry
    let hidden: Bool

    func makeNSView(context: Context) -> ThumbnailView {
        let view = ThumbnailView()
        view.imageScaling = .scaleProportionallyUpOrDown
        return view
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ThumbnailView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 32, height: 32))
    }

    func updateNSView(_ view: ThumbnailView, context: Context) {
        view.show(entry, hidden: hidden, previews: false)
    }
}
