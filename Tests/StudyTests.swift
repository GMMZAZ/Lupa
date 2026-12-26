import AppKit
import CoreText
import SwiftUI

@main
struct StudyTests {
    static func pdf(_ text: String, at url: URL) throws {
        var box = CGRect(x:0,y:0,width:595,height:842)
        guard let context = CGContext(url as CFURL, mediaBox:&box,nil) else {
            throw LupaError("No se pudo crear el PDF de prueba.")
        }
        let font = CTFontCreateWithName("Helvetica" as CFString, 13, nil)
        let attributed = NSAttributedString(string:text,attributes:[NSAttributedString.Key(kCTFontAttributeName as String):font])
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        let frame = CTFramesetterCreateFrame(framesetter,CFRange(),CGPath(rect:box.insetBy(dx:40,dy:45),transform:nil),nil)
        context.beginPDFPage(nil)
        CTFrameDraw(frame,context)
        context.endPDFPage()
        context.closePDF()
    }

    @MainActor static func main() async throws {
        let fm = FileManager.default
        let fixture = URL(fileURLWithPath:fm.currentDirectoryPath,isDirectory:true)
            .appendingPathComponent("build/subjects-\(UUID())",isDirectory:true)
        defer { try? fm.removeItem(at:fixture) }
        let downloads = fixture.appendingPathComponent("Descargas",isDirectory:true)
        let documents = fixture.appendingPathComponent("Documentos",isDirectory:true)
        let batxi = documents.appendingPathComponent("Batxi",isDirectory:true)
        let physics = batxi.appendingPathComponent("Fi\u{301}sica",isDirectory:true)
        let chemistry = batxi.appendingPathComponent("Qui\u{301}mica",isDirectory:true)
        let philosophy = batxi.appendingPathComponent("Filosofia",isDirectory:true)
        for folder in [downloads,physics,chemistry,philosophy] {
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        }
        try pdf("""
        Física · electromagnetisme
        El camp magnètic travessa l'espira. La llei de Faraday determina la inducció.
        Calcula també el camp elèctric i la càrrega elèctrica.
        """, at:downloads.appendingPathComponent("Electromagnetisme.pdf"))
        try pdf("""
        Química · Termodinàmica
        Calcula l'entalpia de reacció amb la llei de Hess. L'energia lliure de Gibbs
        indica el sentit del procés. Relaciona l'entalpia amb l'entropia i compara amb la física.
        """, at:downloads.appendingPathComponent("Exercicis_termodinamica.pdf"))
        try pdf("""
        Filosofía · El mito de la caverna de Platón
        Describe el mundo de las ideas y la relación de Platón con el conocimiento.
        """, at:downloads.appendingPathComponent("sidubsvi.pdf"))
        try pdf("Recibo",at:downloads.appendingPathComponent("archivo.pdf"))
        try pdf("""
        Biología. En genética, Mendel estudió la herencia.
        La meiosis reparte los cromosomas y la mitosis conserva su número.
        """, at:downloads.appendingPathComponent("Documento.pdf"))

        precondition(StudyClassification.isGeneric("sidubsvi"))
        precondition(!StudyClassification.isGeneric("Termodinámica"))
        let current = Date()
        let settling = try await StudyInbox.scan(downloads:downloads,documents:documents,excluded:[],
                                                  ocr:false,previous:[:],now:current)!
        precondition(settling.plans.isEmpty)
        let settled = current.addingTimeInterval(40)
        let result = try await StudyInbox.scan(downloads:downloads,documents:documents,excluded:[],
                                                ocr:false,previous:[:],now:settled)!
        precondition(result.uncertain == 1 && result.plans.count == 4)
        let plans = Dictionary(uniqueKeysWithValues:result.plans.map { ($0.subject,$0) })
        precondition(plans[.physics]?.folder?.path == physics.path)
        precondition(plans[.physics]?.filename == "Electromagnetisme.pdf")
        precondition(plans[.chemistry]?.folder?.path == chemistry.path)
        precondition(plans[.chemistry]?.filename == "Exercicis_termodinamica.pdf")
        precondition(plans[.philosophy]?.folder?.path == philosophy.path)
        precondition(plans[.philosophy]?.filename == "Apuntes de Platón.pdf")
        precondition(plans[.biology]?.createsFolder == true)
        precondition(fm.fileExists(atPath:downloads.appendingPathComponent("sidubsvi.pdf").path))
        let unchanged = try await StudyInbox.scan(downloads:downloads,documents:documents,excluded:[],
                                                   ocr:false,previous:result.cache,now:settled,refreshDestinations:false)
        precondition(unchanged == nil)

        let other = documents.appendingPathComponent("Otro curso/Química",isDirectory:true)
        try fm.createDirectory(at:other,withIntermediateDirectories:true)
        let ambiguous = try await StudyInbox.scan(downloads:downloads,documents:documents,excluded:[],
                                                   ocr:false,previous:result.cache,now:settled)!
        precondition(ambiguous.plans.first { $0.subject == .chemistry }?.ready == false)

        var edited = plans[.philosophy]!
        edited.editedName = "../Salir"
        precondition(!edited.ready)
        edited.editedName = "Apuntes de filosofía"
        let conflict = philosophy.appendingPathComponent(edited.filename)
        try "Conservar".write(to:conflict,atomically:true,encoding:.utf8)
        let record = try StudyInbox.move(edited,from:downloads)
        precondition(record.new.hasSuffix("Apuntes de filosofía 2.pdf"))
        let oldBytes = try String(contentsOf:conflict,encoding:.utf8)
        precondition(oldBytes == "Conservar")
        let biologyRecord = try StudyInbox.move(plans[.biology]!,from:downloads)
        precondition(fm.fileExists(atPath:biologyRecord.new))
        let group = OperationRecord.group([record,biologyRecord])!
        precondition(group.new == "Varias carpetas")
        let undone = Files.undoGroup(group)
        precondition(undone.completed == 2 && fm.fileExists(atPath:edited.entry.path))

        let changed = plans[.chemistry]!
        let changedURL = changed.entry.url
        try Data("Cambio posterior".utf8).write(to:changedURL,options:.atomic)
        do {
            _ = try StudyInbox.move(changed,from:downloads)
            preconditionFailure("La propuesta no se puede aplicar si el archivo ha cambiado.")
        } catch { }
        let extras=fixture.appendingPathComponent("Pruebas")
        try fm.createDirectory(at:extras,withIntermediateDirectories:true)
        try pdf("Número de factura 118 · base imponible €260 · IVA incluido",at:extras.appendingPathComponent("Documento.pdf"))
        try pdf("Los patines de competición deben llevar una rueda de repuesto.",at:extras.appendingPathComponent("Reglamento.pdf"))
        let topic=CustomTopic(name:"Patinaje",words:"patines, rueda",directory:chemistry.path)
        let extended=try await StudyInbox.scan(downloads:extras,documents:documents,excluded:[],ocr:false,previous:[:],
            now:Date().addingTimeInterval(40),topics:[topic])!
        precondition(extended.plans.count==2)
        precondition(extended.plans.first{$0.customName=="Patinaje"}?.folder?.path==chemistry.path)
        precondition(extended.plans.first{$0.customName=="Facturas"}?.createsFolder==true)
        precondition(!fm.fileExists(atPath:documents.appendingPathComponent("Facturas").path))
        print("OK · sugerencias de facturas y categorías personalizadas sin crear carpetas")
        print("OK · PDF bilingües, Física y Química, nombre genérico, carpetas existentes y nuevas, ambigüedad, colisiones y deshacer")
    }
}
