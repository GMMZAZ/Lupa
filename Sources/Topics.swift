import SwiftUI

struct CustomTopic:Codable,Identifiable,Equatable {
    var id=UUID()
    var name:String
    var words:String
    var directory:String?
    var termsList:[String] {
        Array(Set(words.split(separator:",").map { terms(normalized(String($0))).joined(separator:" ") }.filter{$0.count>=3}))
    }
    static let presets:[CustomTopic]=[
        .init(name:"Facturas",words:"factura, número de factura, iva, base imponible, importe total, rebut, recibo, total a pagar, invoice"),
        .init(name:"Viajes",words:"tarjeta de embarque, número de vuelo, boarding pass, porta d embarcament, reserva de hotel, check in, pasajero, bitllet"),
        .init(name:"Trámites",words:"sede electrónica, seu electrònica, código seguro de verificación, justificant de registre, registro de entrada, administración pública"),
        .init(name:"Trabajo",words:"contrato de trabajo, contrato laboral, nómina, salari base, salario base, empresa, remuneración"),
        .init(name:"Casa",words:"contrato de alquiler, arrendatario, arrendador, lloguer, arrendamiento, referencia catastral"),
        .init(name:"Salud",words:"informe médico, historial clínico, informe clínic, diagnóstico, paciente, pacient, prescripción, receta médica"),
        .init(name:"Proyectos",words:"plan de proyecto, cronograma, entregables, fases del proyecto, pla de projecte, presupuesto del proyecto"),
        .init(name:"Manuales",words:"manual de usuario, manual de instrucciones, guia de instalacion, user manual, guía rápida, instrucciones de uso"),
        .init(name:"Recetas",words:"ingredientes, ingredients, tiempo de cocción, preparación, cucharadas, raciones, elaboració, forn")
    ]

    static func match(_ text:String,name:String,rules:[CustomTopic])->CustomTopic? {
        let body=" "+terms(normalized(text)).joined(separator:" ")+" "
        let filename=" "+terms(normalized(name)).joined(separator:" ")+" "
        let ranked=rules.compactMap { rule->(CustomTopic,Int)? in
            var score=0
            for phrase in rule.termsList {
                let key=" "+phrase+" "
                if body.contains(key) {score+=phrase.contains(" ") ? 4:2}
                if filename.contains(key) {score+=2}
            }
            guard score>=4 || (score==2 && rule.termsList.count==1) else {return nil}
            return (rule,score)
        }.sorted{$0.1>$1.1}
        guard let best=ranked.first,best.1>(ranked.dropFirst().first?.1 ?? 0) else {return nil}
        return best.0
    }

    static func classify(_ text:String,name:String,custom:[CustomTopic])->CustomTopic? {
        if let match=match(text,name:name,rules:custom) {return match}
        let names=Set(custom.map{normalized($0.name)})
        return match(text,name:name,rules:presets.filter{!names.contains(normalized($0.name))})
    }
}

enum SmartTitle {
    static func title(_ text:String,topic:String?,item:Entry)->String {
        let line=text.prefix(2000).split(whereSeparator:\.isNewline).map {
            $0.split(whereSeparator:\.isWhitespace).joined(separator:" ")
        }.first { (6...96).contains($0.count) && $0.filter(\.isLetter).count>=5 && !$0.contains("://") }
        if let line {
            let clean=line.components(separatedBy:CharacterSet(charactersIn:"/:").union(.controlCharacters)).joined(separator:"-")
            if BatchPlan.safe(clean) {return clean}
        }
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.dateFormat="yyyy-MM-dd HH.mm.ss"
        let category=topic ?? (item.kind == .image ? "Foto":item.kind == .folder ? "Carpeta":item.kind == .video ? "Vídeo":item.kind == .audio ? "Audio":"Archivo")
        return category+" · "+formatter.string(from:item.modified)
    }
    static func suggest(_ item:Entry,ocr:Bool,topics:[CustomTopic])->String {
        let text=String(Extraction.read(item,ocr:ocr,pageLimit:4).map{String($0.body.prefix(3000))}.joined(separator:"\n").prefix(10000))
        let stem=(item.name as NSString).deletingPathExtension
        let custom=CustomTopic.classify(text,name:stem,custom:topics)
        if custom==nil,let study=StudyClassification.classify(name:stem,text:text) {
            return study.title(for:"Documento",text:text)
        }
        return title(text,topic:custom?.name,item:item)
    }
}

struct TopicEditor:View {
    @ObservedObject var model:Model
    @ViewState private var draft=CustomTopic(name:"",words:"")
    private var valid:Bool {
        BatchPlan.safe(draft.name) && !draft.termsList.isEmpty &&
        !model.topics.contains{$0.id != draft.id && normalized($0.name)==normalized(draft.name)}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Además de las asignaturas, Lupa reconoce estas categorías. Elige una para ajustar sus palabras y su destino o define tu propio tema.").foregroundStyle(.secondary)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3)) {
                ForEach(CustomTopic.presets) {preset in
                    Button(preset.name) {
                        draft=model.topics.first(where:{normalized($0.name)==normalized(preset.name)}) ?? preset
                    }.frame(maxWidth:.infinity)
                }
            }
            Divider()
            HStack {
                TextField("Nombre del tema",text:$draft.name)
                Button("Nuevo"){draft=CustomTopic(name:"",words:"")}
            }
            TextField("Palabras o expresiones separadas por comas",text:$draft.words,axis:.vertical).lineLimit(2...4)
            HStack {
                Text(draft.directory ?? "Documentos/"+(draft.name.isEmpty ? "Nombre del tema":draft.name)).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Spacer()
                if draft.directory != nil {Button("Restablecer"){draft.directory=nil}}
                Button("Elegir carpeta…") {
                    let panel=NSOpenPanel()
                    panel.canChooseDirectories=true
                    panel.canChooseFiles=false
                    panel.canCreateDirectories=true
                    if panel.runModal() == .OK {draft.directory=panel.url?.resolvingSymlinksInPath().path}
                }
            }
            HStack {
                Text("Mis reglas").font(.headline)
                Spacer()
                Button("Guardar tema") {
                    draft.name=draft.name.trimmingCharacters(in:.whitespacesAndNewlines)
                    model.topics.removeAll{$0.id==draft.id}
                    model.topics.append(draft)
                    draft=CustomTopic(name:"",words:"")
                    model.reloadTopics()
                }.disabled(!valid).keyboardShortcut(.defaultAction)
            }
            ScrollView {
                LazyVStack {
                    ForEach(model.topics) {rule in
                        HStack {
                            Text(rule.name).fontWeight(.medium)
                            Text(rule.words).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            Button("Editar"){draft=rule}
                            Button("Quitar"){
                                model.topics.removeAll{$0.id==rule.id}
                                model.reloadTopics()
                            }
                        }
                    }
                }
            }
            Text("Las carpetas nuevas se crean solo cuando apruebas los movimientos. Quitar una regla conserva tus archivos.").font(.caption).foregroundStyle(.secondary)
        }.padding(20)
    }
}
extension Model {
    func reloadTopics() {
        studyCache.removeAll()
        studyTask?.cancel()
        if studyTask==nil {refreshStudyInbox(force:true)}
        else {
            Task { @MainActor [weak self] in
                await self?.studyTask?.value
                self?.refreshStudyInbox(force:true)
            }
        }
    }
}
