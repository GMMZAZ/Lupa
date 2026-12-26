import Foundation

enum Command: Equatable {
    case location(String), organize, duplicates, history, heavy
    case window(String), launch(String), closeOthers(String), convert(String), path, preview, refresh, folder
    static let tips = ["Busca los PDF de ayer", "Imágenes de esta semana", "Archivos de más de 100 MB", "Abrir Descargas", "Organizar descargas", "Buscar duplicados", "Archivos pesados", "Historial", "Ventana a la izquierda", "Centrar ventana", "Maximizar ventana", "Convertir a JPG", "Copiar ruta"]
    // Plegadas una sola vez: el panel rápido las compara en cada pulsación.
    static let foldedTips = tips.map(normalized)
    static let apps=["safari":"com.apple.Safari","finder":"com.apple.finder","chrome":"com.google.Chrome","spotify":"com.spotify.client","vscode":"com.microsoft.VSCode","vs code":"com.microsoft.VSCode","mail":"com.apple.mail","calendario":"com.apple.iCal","notas":"com.apple.Notes","terminal":"com.apple.Terminal"]
    static func parse(_ raw: String) -> Command? {
        let s = normalized(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        switch s {
        case "organizar", "organizar descargas","organiza mis descargas","organiza descargas","ordenar descargas": return .organize
        case "duplicados","buscar duplicados","busca duplicados","busca archivos duplicados":return .duplicates
        case "archivos pesados","archivos grandes","los archivos mas pesados":return .heavy
        case "historial","ver historial":return .history
        case "actualizar","reindexar":return .refresh
        case "nueva carpeta","crear carpeta":return .folder
        case "vista rapida","previsualizar":return .preview
        case "copiar ruta","copia la ruta":return .path
        default:break
        }
        for word in ["izquierda","derecha","centrar","maximizar","centro","maximiza","centra"] {
            if s == word || (terms(s).contains("ventana") && terms(s).contains(word)) {return .window(word)}
        }
        for type in ["jpg","jpeg","png","pdf"] where s.hasSuffix(" a "+type) &&
            ["convierte ","convertir ","pasa ","pasar "].contains(where:s.hasPrefix) {return .convert(type)}
        for verb in ["cierra todo excepto ","cerrar todo excepto ","cierra todo menos "] where s.hasPrefix(verb) {
            let app=String(s.dropFirst(verb.count))
            if apps[app] != nil {return .closeOthers(app)}
        }
        for verb in ["abre ","abrir "] where s.hasPrefix(verb) {
            let target = String(s.dropFirst(verb.count))
            if ["descargas","documentos","escritorio","imagenes","carpeta personal","todo el mac","mac","recientes","aplicaciones","musica","peliculas","videos","icloud","icloud drive","airdrop","red","compartido"].contains(target) {return .location(target)}
            if apps[target] != nil {return .launch(target)}
        }
        return nil
    }
}

extension Query {
    static func interpret(_ raw: String, kind: Kind = .all, order: Order = .best,
                          scope: Scope = .both, exact: Bool = false, now: Date = Date()) -> Query {
        if exact {return Query(raw, kind:kind,order:order,exact:true)}
        var s = normalized(raw).trimmingCharacters(in:.whitespacesAndNewlines)
        let original = s
        var type = kind, ext = Set<String>(), interval: DateInterval?
        var minimum: Int?, maximum: Int?
        let cal = Calendar.current
        let today = cal.startOfDay(for:now)
        func remove(_ pattern: String) -> Bool {
            guard let r = s.range(of:pattern, options:.regularExpression) else {return false}
            s.replaceSubrange(r,with:" ")
            return true
        }
        let natural = remove(#"^(?:busca(?:r|me)?|encuentra(?:me)?|muestrame|ensename)\s+"#)
        let downloaded = s.contains("descarg")
        if remove(#"\b(?:fecha:)?ayer\b"#) {
            interval = DateInterval(start:cal.date(byAdding:.day,value:-1,to:today)!,end:today)
        } else if remove(#"\b(?:fecha:)?hoy\b"#) {
            interval = cal.dateInterval(of:.day,for:now)
        } else if remove(#"\b(?:la semana pasada|semana pasada)\b"#) {
            interval = cal.dateInterval(of:.weekOfYear,for:cal.date(byAdding:.day,value:-7,to:now)!)
        } else if remove(#"\b(?:esta semana|fecha:semana)\b"#) {
            interval = cal.dateInterval(of:.weekOfYear,for:now)
        } else if remove(#"\b(?:el )?ano pasado\b"#) {
            interval = cal.dateInterval(of:.year,for:cal.date(byAdding:.year,value:-1,to:now)!)
        }
        if let range = s.range(of:#"(?:peso:|mas de |menos de |mayores de |menores de )\s*[<>]?\s*\d{1,8}\s*(?:gb|mb|kb|megas|gigas)\b"#,options:.regularExpression) {
            let part = String(s[range])
            let amount = Int(part.filter(\.isNumber)) ?? 0
            let bytes = amount * (part.contains("g") && !part.contains("megas") ? 1_000_000_000 : part.contains("kb") ? 1000 : 1_000_000)
            if part.contains("<") || part.contains("men") {maximum = bytes} else {minimum = bytes}
            s.replaceSubrange(range,with:" ")
        }
        if let range = s.range(of:#"\btipo:[a-z0-9]+\b"#,options:.regularExpression) {
            let value = String(s[range].dropFirst(5))
            if let k = Kind.allCases.first(where:{normalized($0.rawValue).hasPrefix(value) && value.count >= 3}) {type = k}
            else if value == "imagen" {type = .image}
            else {ext = [value]}
            s.replaceSubrange(range,with:" ")
        }
        if natural || interval != nil || minimum != nil || maximum != nil {
            if remove(#"\bpdfs?\b"#) {ext = ["pdf"]}
            if remove(#"\b(?:imagenes|imagen|fotos?)\b"#) {type = .image}
            if remove(#"\bvideos?\b"#) {type = .video}
            if remove(#"\bdocumentos?\b"#) {type = .document}
            let noise = stopwords.union(["todos","todas","mis","mi","que","descargue","descargados","descargadas","archivos","archivo","contienen","contiene","modificados","modificadas","ultimo","ultima"])
            s = terms(s).filter{!noise.contains($0)}.joined(separator:" ")
        }
        var result = Query(s,kind:type,order:order == .best && original.contains("ultim") ? .date:order)
        result.scope = scope
        result.extensions = ext
        result.dates = interval
        result.downloaded = downloaded
        result.minimum = minimum
        result.maximum = maximum
        return result
    }
}
