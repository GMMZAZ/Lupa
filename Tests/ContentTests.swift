import AppKit
import PDFKit

@main
struct ContentTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("lupa-"+UUID().uuidString,isDirectory:true).resolvingSymlinksInPath()
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:root)}
        let pdf = root.appendingPathComponent("isduhfsif.pdf")
        let ctx = CGContext(pdf as CFURL, mediaBox:nil, nil)!
        for line in ["Sin título","Física y electromagnetismo. El campo eléctrico."] {
            ctx.beginPDFPage(nil)
            ctx.textPosition = CGPoint(x:55,y:300)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string:line,attributes:[.font:NSFont.systemFont(ofSize:16)])),ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        let other = root.appendingPathComponent("x.md")
        try "Teorema de Pitágoras".write(to:other,atomically:true,encoding:.utf8)
        let scan = try Scanner.scan(root,hidden:false)
        let path = root.appendingPathComponent("index.sqlite")
        let db = try LocalIndex(path)
        try db.sync(scan.entries,ocr:false){_,_ in}
        let reader = try LocalIndex(path,readOnly:true)
        for text in ["apuntes de física","pauntes de física","fí sica","fisica","fisca","fiscica","fsica","electromganetismo","fisca electromagnetismo","fisica, electromagnetismo","campoelectrico","busca los pdf de física"] {
            let hits = try reader.matches(.interpret(text))
            precondition(hits.count == 1 && hits[0].passage?.page == 2 && hits[0].name == "isduhfsif.pdf","Falló: "+text)
            print(text,"→",hits[0].name,hits[0].passage!.snippet)
        }
        let cached = try reader.cached()
        precondition(cached.count == 2)
        try db.sync(scan.entries,ocr:false){_,count in precondition(count==0)}
        try "nueva lección".write(to:other,atomically:true,encoding:.utf8)
        try fm.removeItem(at:pdf)
        let updated = try Scanner.scan(root,hidden:false).entries.filter{$0.name=="x.md"}
        try db.sync(updated,ocr:false){_,_ in}
        for stale in ["fisica","pitagoras"] {
            let hits = try reader.matches(Query(stale))
            precondition(hits.isEmpty)
        }
        let matches = try reader.matches(Query("leccion"))
        precondition(matches.count==1)
        for name in ["fisca","apuntesfisica","apuntes de fisica","físi ca","fiscia"] {
            precondition(Query(name).rank(Entry(path:"/Apuntes_Física.pdf")) != nil)
        }
        precondition(Query.interpret("archivos de más de 500 megas").minimum == 500000000)
        precondition(Query.interpret("los PDF que descargué ayer").extensions == ["pdf"])
        precondition(Command.parse("cierra todo excepto VS Code") == .closeOthers("vs code"))
        precondition(Command.parse("cierra todo excepto algo") == nil)
        precondition(Command.parse("Pon esta ventana a la izquierda") == .window("izquierda"))
        print("OK PDF, página, texto, errores, filtros, caché y actualización")
    }
}
