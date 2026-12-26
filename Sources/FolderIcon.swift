import AppKit
import UniformTypeIdentifiers

enum FolderIcon {
    // Look only at the first qualifying child. Packages and subfolders count,
    // but their contents never need to be opened for the icon.
    static func hasContents(_ url: URL, hidden: Bool) -> Bool? {
        var options: FileManager.DirectoryEnumerationOptions = [.skipsSubdirectoryDescendants, .skipsPackageDescendants]
        if !hidden { options.insert(.skipsHiddenFiles) }
        var failed = false
        guard let directory = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [],
                options: options, errorHandler: { _, _ in failed = true; return false }) else { return nil }
        if directory.nextObject() != nil { return true }
        return failed ? nil : false
    }

    static let empty = NSWorkspace.shared.icon(for: .folder)

    static let unavailable = NSImage(size: NSSize(width: 128, height: 128), flipped: false) { rect in
        empty.draw(in: rect)
        let badge = NSImage(systemSymbolName: "questionmark.circle.fill", accessibilityDescription: "Contenido desconocido")?
            .withSymbolConfiguration(.init(paletteColors: [.white, .darkGray]))
        badge?.draw(in: NSRect(x: rect.maxX - 49, y: rect.minY, width: 49, height: 49))
        return true
    }

    // A landscape sheet behind the front panel, in 100-point icon space.
    static let lip:CGFloat = 74
    static func sheet(opening:CGFloat) {
        let top=lip+5+1.5*opening
        let paper=NSBezierPath(roundedRect:NSRect(x:11,y:top-48,width:78,height:48),xRadius:2,yRadius:2)
        NSGraphicsContext.saveGraphicsState()
        defer {NSGraphicsContext.restoreGraphicsState()}
        let shadow=NSShadow()
        shadow.shadowOffset=NSSize(width:0,height:0.4)
        shadow.shadowBlurRadius=1
        shadow.shadowColor=NSColor.black.withAlphaComponent(0.22)
        shadow.set()
        NSColor.white.setFill()
        paper.fill()
    }

    static let full = NSImage(size:NSSize(width:128,height:128),flipped:false) { rect in
        empty.draw(in:rect)
        guard let c=NSGraphicsContext.current?.cgContext else {return false}
        c.saveGState()
        defer {c.restoreGState()}
        c.translateBy(x:rect.minX,y:rect.minY)
        c.scaleBy(x:rect.width/100,y:rect.height/100)
        c.clip(to:CGRect(x:0,y:lip,width:100,height:100-lip))
        sheet(opening:0)
        return true
    }
}
