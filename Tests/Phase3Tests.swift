import AppKit
import SwiftUI

@main struct Phase3Tests {
    static func wait(_ done:()->Bool)->Bool {
        let until=Date(timeIntervalSinceNow:8)
        repeat {if done() {return true};RunLoop.main.run(until:Date(timeIntervalSinceNow:0.01))} while Date()<until
        return false
    }

    static func main() throws {
        setbuf(stdout,nil)
        NSApplication.shared.setActivationPolicy(.prohibited)
        let fm=FileManager.default
        let base=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/"+UUID().uuidString)
        let root=base.appendingPathComponent("root")
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:base)}
        LocalIndex.directory=base.appendingPathComponent("cache")
        let original=root.appendingPathComponent("001.dat")
        for i in 0..<120 {try Data([1]).write(to:root.appendingPathComponent(String(format:"%03d.dat",i)))}
        let old=try Scanner.scan(root,hidden:false,direct:true).entries
        try Data([1,2,3]).write(to:original)
        let deleted=root.appendingPathComponent("002.dat"),renamed=root.appendingPathComponent("new.dat")
        try fm.moveItem(at:deleted,to:renamed)
        let hidden=root.appendingPathComponent(".hidden")
        try Data([0]).write(to:hidden)
        let current=try Scanner.scan(root,hidden:false,direct:true).entries
        let fresh=try Scanner.scan(root,hidden:false,direct:true).entries
        precondition(current.elementsEqual(fresh,by:RowRefresh.same))
        precondition(current.first{$0.path==original.path}?.bytes==3 && !current.contains{$0.path==deleted.path})
        let all=try Scanner.scan(root,hidden:true,direct:true,excluded:[renamed.path]).entries
        precondition(all.contains{$0.path==hidden.path} && !all.contains{$0.path==renamed.path})
        let insertion=try RowRefresh.prepare(old,current,revision:7)
        precondition(insertion==nil)
        var metadata=old
        metadata[3].modified=Date.distantFuture
        let change=try RowRefresh.prepare(old,metadata,revision:7)
        precondition(change?.revision==7 && change?.changed==[3])
        let paths=RowRefresh.paths([2,10,11],in:old)
        precondition(RowRefresh.recover(paths,in:old)==[2,10,11])
        print("OK carpetas, frescura, filtros y selección")

        let rect=NSRect(x:-20000,y:-20000,width:800,height:540)
        let window=NSWindow(contentRect:rect,styleMask:[.titled],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        let host=NSView(frame:NSRect(origin:.zero,size:rect.size))
        window.contentView=host
        window.orderFrontRegardless()
        let png=base.appendingPathComponent("preview.png")
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:400,pixelsHigh:300,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        memset(bitmap.bitmapData!,200,bitmap.bytesPerRow*bitmap.pixelsHigh)
        try bitmap.representation(using:.png,properties:[:])!.write(to:png)
        let entry=Entry(path:png.path),placeholder=FileIcon.placeholder(entry)
        let thumbs=(0..<3).map{ThumbnailView(frame:NSRect(x:$0*100,y:0,width:96,height:72))}
        for view in thumbs {host.addSubview(view);view.show(entry,hidden:false)}
        thumbs[0].clearConfiguration()
        precondition(wait {thumbs[1].image !== placeholder && thumbs[2].image !== placeholder})
        precondition(thumbs[0].image === placeholder && thumbs[1].image === thumbs[2].image)
        let pixels=thumbs[1].image?.cgImage(forProposedRect:nil,context:nil,hints:nil)
        precondition(pixels?.width==208 && pixels?.height==156)
        print("OK miniaturas compartidas, cancelación aislada y resolución")

        let a=Model(defaults:nil),b=Model(defaults:nil)
        b.showGrid=true
        window.contentView=NSHostingView(rootView:HStack {ResultList(model:a);FilesGrid(model:b)})
        a.navigate(root);b.navigate(root)
        let ready=wait{!a.busy && !b.busy && !a.searching && !b.searching && a.table?.numberOfRows==120 && b.grid?.numberOfItems(inSection:0)==120}
        if !ready {print("pane setup",a.matches.count,b.matches.count,a.table?.numberOfRows ?? -1,b.grid?.numberOfItems(inSection:0) ?? -1,a.issue ?? "",b.issue ?? "")}
        precondition(ready)
        let table=a.table!,grid=b.grid!
        table.scrollRowToVisible(40);table.selectRowIndexes([40,41],byExtendingSelection:false)
        grid.select([70,71]);grid.scrollToItems(at:[IndexPath(item:70,section:0)],scrollPosition:.nearestVerticalEdge)
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))
        let rowOrigin=table.enclosingScrollView!.contentView.bounds.origin,gridOrigin=grid.enclosingScrollView!.contentView.bounds.origin
        let versionA=a.revision,versionB=b.revision
        try fm.setAttributes([.modificationDate:Date(timeIntervalSince1970:1700000000)],ofItemAtPath:original.path)
        a.scan();b.scan()
        precondition(wait{!a.busy && !b.busy && !a.searching && !b.searching && table.revision>versionA && grid.revision>versionB})
        precondition(a.rowRefresh?.changed.count==1 && b.rowRefresh?.changed.count==1)
        precondition(table.selectedRowIndexes==[40,41] && grid.selectionIndexes==[70,71])
        precondition(table.enclosingScrollView!.contentView.bounds.origin==rowOrigin && grid.enclosingScrollView!.contentView.bounds.origin==gridOrigin)
        a.forget();b.forget();window.close()
        print("OK lista y cuadrícula: actualización parcial, selección y desplazamiento independientes")
    }
}