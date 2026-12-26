import Foundation

@main
struct SearchTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("lupa-tests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        func file(_ path: String, _ contents: String = "") throws {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: url)
        }
        try file("Cliente A/Árbol 2026.pdf", "contenido privado")
        try file("Cliente B/Árbol 2026.pdf")
        try file("Cliente B/Arbol.jpeg")
        try file("Árbol")
        try file("mi-arbol.txt")
        try file("cafe\u{301} final (2).PDF")
        try file(".oculta/secreto")
        try file(".env")
        try file("Diseño.app/Contents/Info.plist")
        try fm.createSymbolicLink(at: root.appendingPathComponent("vuelta"), withDestinationURL: root)

        let scan = try Scanner.scan(root, hidden: false)
        precondition(scan.failures == 0, "Errores en lectura: \(String(describing: scan.firstError))")
        let all = scan.entries
        func find(_ text: String, _ kind: Kind = .all, _ order: Order = .best, exact: Bool = false) -> [String] {
            try! Query(text, kind: kind, order: order, exact: exact).results(in: all).map(\.name)
        }
        precondition(find("ARBOL").prefix(2).elementsEqual(["Árbol", "Arbol.jpeg"]))
        precondition(find("  arbol ", exact: true) == ["Árbol"])
        precondition(find("2026 árBoL", .document).count == 2)
        precondition(find("rbo", .image) == ["Arbol.jpeg"])
        precondition(find("CAFE (2)").count == 1)
        precondition(find("", .folder, .name) == ["Cliente A", "Cliente B"])
        precondition(find(".pdf", .all, .size).first == "Árbol 2026.pdf")
        precondition(find("cliente a").count == 1 && find("contenido privado").isEmpty)
        precondition(find("secreto").isEmpty && find(".env").isEmpty)
        precondition(find("Diseño.app").count == 1 && find("Info.plist").isEmpty)
        precondition(find("vuelta").count == 1)
        let ten = Entry(path:"/Foto 10.png",modified:Date(timeIntervalSince1970:10),bytes:2)
        let two = Entry(path:"/Foto 2.png",modified:Date(timeIntervalSince1970:2),bytes:10)
        let folder = Entry(path:"/Carpeta",folder:true)
        func sorted(_ order:Order) -> [String] {
            try! Query("",order:order).results(in:[ten,folder,two]).map(\.name)
        }
        precondition(sorted(.name) == [folder.name,two.name,ten.name])
        precondition(sorted(.reverseName) == [ten.name,two.name,folder.name])
        precondition(sorted(.date) == [ten.name,two.name,folder.name])
        precondition(sorted(.oldest) == [folder.name,two.name,ten.name])
        precondition(sorted(.size) == [two.name,ten.name,folder.name])
        precondition(sorted(.smallest) == [ten.name,two.name,folder.name])
        precondition(sorted(.type) == [folder.name,two.name,ten.name])
        for option in Order.criteria where option != .best {
            precondition(option.reversed.reversed == option)
            precondition(option.reversed.criterion == option)
            precondition(option.reversed.descending != option.descending)
        }
        let pdf = Entry(path:"/Ejemplo.pdf")
        let types = try Query("", order:.reverseType).results(in:[pdf,folder,two])
        precondition(types.map(\.path) == [folder.path,two.path,pdf.path])
        let hidden = try Scanner.scan(root, hidden: true)
        precondition(hidden.entries.contains { $0.name == "secreto" } && hidden.entries.contains { $0.name == ".env" })
        let missing = try Scanner.scan(root.appendingPathComponent("ausente"), hidden: false)
        precondition(missing.failures != 0 && missing.entries.isEmpty)
        let many = (0..<100_000).map { Entry(path: "/tmp/Proyecto-\($0).pdf") }
        let start = ProcessInfo.processInfo.systemUptime
        let hits = try Query("cto-999").results(in: many)
        precondition(hits.count == 111)
        let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
        print("OK · 100.000 nombres en memoria · 111 resultados · \(Int(elapsed)) ms")
        let begin=ProcessInfo.processInfo.systemUptime
        let approx=try Query("proycto").results(in:many)
        precondition(approx.count==many.count)
        print("100.000 coincidencias aproximadas ordenadas en",Int((ProcessInfo.processInfo.systemUptime-begin)*1000),"ms")
    }
}
