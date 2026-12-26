import AppKit

@main
struct Formats {
    static func main() throws {
        let fm=FileManager.default
        let root=fm.temporaryDirectory.appendingPathComponent("lupa-formats-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:root)}
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1200,pixelsHigh:300,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
        NSColor.white.setFill()
        NSRect(x:0,y:0,width:1200,height:300).fill()
        let title=NSAttributedString(string:"Física y electromagnetismo",attributes:[.font:NSFont.systemFont(ofSize:72),.foregroundColor:NSColor.black])
        title.draw(at:NSPoint(x:80,y:100))
        NSGraphicsContext.current=nil
        let out=root.appendingPathComponent("abc.png")
        let bytes=bitmap.representation(using:.png,properties:[:])!
        try bytes.write(to:out)
        let e=Entry(path:out.path,bytes:bytes.count)
        precondition(Extraction.read(e,ocr:false).isEmpty)
        let recognized=Extraction.read(e,ocr:true)
        print("OCR",recognized.map(\.body));fflush(stdout)
        precondition(recognized.first?.body.lowercased().contains("electromagnetismo")==true)
        let xml="<w:document xmlns:w=\"test\"><w:body><w:p><w:r><w:t>Primera lección de electromagnetismo</w:t></w:r></w:p></w:body></w:document>"
        try fm.createDirectory(at:root.appendingPathComponent("word"),withIntermediateDirectories:true)
        try xml.write(to:root.appendingPathComponent("word/document.xml"),atomically:true,encoding:.utf8)
        let p=Process()
        p.executableURL=URL(fileURLWithPath:"/usr/bin/zip")
        p.currentDirectoryURL=root
        p.arguments=["-q","test.docx","word/document.xml"]
        try p.run()
        p.waitUntilExit()
        let doc=Entry(path:root.appendingPathComponent("test.docx").path,bytes:500)
        let paragraphs=Extraction.read(doc,ocr:false)
        print("DOCX",paragraphs.map(\.body));fflush(stdout)
        precondition(paragraphs.first?.body.contains("electromagnetismo")==true)
    }
}
