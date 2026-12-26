import Foundation

enum Kind: String, CaseIterable {
    case all = "Todo", folder = "Carpetas", document = "Documentos", image = "Imágenes"
    case video = "Vídeos", audio = "Audio", code = "Código", archive = "Comprimidos", other = "Otros"

    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .folder: return "folder"
        case .document: return "doc.text"
        case .image: return "photo"
        case .video: return "film"
        case .audio: return "waveform"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .archive: return "archivebox"
        case .other: return "ellipsis.circle"
        }
    }

    static func classify(_ ext: String) -> Kind {
        switch ext.lowercased() {
        case "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "key", "numbers", "rtf", "rtfd", "txt", "md", "epub", "csv", "odt", "ods", "odp": return .document
        case "jpg", "jpeg", "png", "gif", "webp", "svg", "heic", "heif", "tiff", "tif", "bmp", "raw", "cr2", "dng", "avif", "psd", "ai", "ico", "icns": return .image
        case "mov", "mp4", "m4v", "webm", "mkv", "avi", "mpg", "mpeg", "wmv": return .video
        case "mp3", "m4a", "m4b", "flac", "wav", "aac", "ogg", "aiff", "aif", "opus": return .audio
        case "swift", "m", "h", "c", "cpp", "js", "ts", "jsx", "tsx", "css", "html", "scss", "xml", "vue", "json", "yaml", "yml", "py", "php", "rb", "rs", "go", "java", "sh", "sql", "applescript": return .code
        case "zip", "rar", "tar", "gz", "xz", "bz2", "7z", "zst": return .archive
        default: return .other
        }
    }
}

enum Order: CaseIterable {
    case best, name, reverseName, date, oldest, size, smallest, type, reverseType

    // Each menu entry selects a default direction. The arrow switches within that pair.
    static let criteria: [Order] = [.best, .name, .date, .size, .type]

    var criterion: Order {
        switch self {
        case .reverseName: return .name
        case .oldest: return .date
        case .smallest: return .size
        case .reverseType: return .type
        default: return self
        }
    }

    var reversed: Order {
        switch self {
        case .name: return .reverseName
        case .date: return .oldest
        case .size: return .smallest
        case .type: return .reverseType
        default: return criterion
        }
    }

    var descending: Bool {
        self == .reverseName || self == .date || self == .size || self == .reverseType
    }

    func title(searching: Bool) -> String {
        switch self {
        case .best: return searching ? "Relevancia" : "Automático"
        case .name, .reverseName: return "Nombre"
        case .date, .oldest: return "Fecha de modificación"
        case .size, .smallest: return "Tamaño"
        case .type, .reverseType: return "Tipo de archivo"
        }
    }
}

func normalized(_ text: String) -> String {
    text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                 locale: Locale(identifier: "es_ES"))
}

struct Entry {
    let path: String
    let name: String
    let key: String
    let kind: Kind
    var modified: Date
    let bytes: Int?
    var added: Date?
    var passage: Passage?
    let compact: String
    let tokens: [String]
    var parent: String { (path as NSString).deletingLastPathComponent }
    var ext: String { (name as NSString).pathExtension.lowercased() }
    var url: URL { URL(fileURLWithPath: path, isDirectory: kind == .folder) }

    init(path: String, folder: Bool = false, modified: Date = .distantPast, bytes: Int? = nil) {
        self.path = path
        let name = (path as NSString).lastPathComponent
        self.name = name
        key = normalized(name)
        tokens = terms(key)
        compact = tokens.joined()
        kind = folder ? .folder : Kind.classify((name as NSString).pathExtension)
        self.modified = modified
        self.bytes = folder ? nil : bytes
    }
}

struct Query: Equatable {
    let phrase: String
    let words: [String]
    let kind: Kind
    let order: Order
    let exact: Bool
    let keys: [String]
    let compact: String
    // Preparado una sola vez por consulta, en lugar de repetirlo con cada
    // archivo examinado: qué claves admiten erratas y sus bytes UTF-8 listos.
    struct FuzzyKey: Equatable {
        let text: String
        let bytes: [UInt8]?   // nil cuando la clave no admite erratas
    }
    let fuzzyKeys: [FuzzyKey]
    let hasFuzzyKey: Bool
    var scope: Scope = .both
    var extensions = Set<String>()
    var dates: DateInterval?
    var downloaded = false
    var minimum: Int?
    var maximum: Int?
    func accepts(_ item: Entry) -> Bool {
        guard kind == .all || item.kind == kind else { return false }
        if !extensions.isEmpty && !extensions.contains(item.ext) { return false }
        if let dates {
            let time = downloaded ? (item.added ?? item.modified) : item.modified
            if time < dates.start || time >= dates.end { return false }
        }
        if let minimum, (item.bytes ?? 0) <= minimum {return false}
        if let maximum, (item.bytes ?? Int.max) >= maximum {return false}
        return true
    }

    init(_ input: String, kind: Kind = .all, order: Order = .best, exact: Bool = false) {
        self.kind = kind
        self.order = order
        self.exact = exact
        phrase = normalized(input.trimmingCharacters(in: .whitespacesAndNewlines))
        let all = terms(phrase)
        let reduced = all.filter { !stopwords.contains($0) }
        keys = reduced.isEmpty ? all : reduced
        compact = keys.joined()
        words = phrase.split(whereSeparator: \.isWhitespace).map(String.init)
        var prepared = [FuzzyKey]()
        prepared.reserveCapacity(keys.count)
        for key in keys {prepared.append(FuzzyKey(text: key, bytes: fuzzyEligible(key) ? Array(key.utf8) : nil))}
        fuzzyKeys = prepared
        hasFuzzyKey = prepared.contains { $0.bytes != nil }
    }

    // Ranks affect ordering only. Every matching filename stays reachable.
    func rank(_ item: Entry) -> Int? {
        guard accepts(item) else { return nil }
        if phrase.isEmpty { return 0 }
        if scope == .content && !exact {return nil}
        let name = item.key
        if name == phrase { return 0 }
        if exact { return nil }
        if name.hasPrefix(phrase) {
            if name.utf8.dropFirst(phrase.utf8.count).first == 46 { return 1 }
            return 2
        }
        if name.range(of: phrase, options: .literal) != nil { return 3 }
        if words.count > 1 && words.allSatisfy({ name.range(of: $0, options: .literal) != nil }) { return 4 }
        if !compact.isEmpty && item.compact.contains(compact) { return 5 }
        if words.count > 1 && keys.count > 1 && keys.allSatisfy({ name.contains($0) }) {return 5}
        if (words.count > 1 || keys.count == 1) && hasFuzzyKey && fuzzyKeys.allSatisfy({ key in
            name.contains(key.text) || (key.bytes != nil && item.tokens.contains { nearbyPrepared(key.bytes!, $0) })
        }) {return 6}
        return nil
    }

    func precedes(_ a:Entry,_ b:Entry)->Bool {
        switch order {
        case .name, .reverseName:
            let result = a.key.localizedStandardCompare(b.key)
            if result != .orderedSame {
                return result == (order == .name ? .orderedAscending : .orderedDescending)
            }
        case .size, .smallest:
            // Folders and entries with unknown sizes stay last in both directions.
            if a.bytes != b.bytes {
                guard let left = a.bytes, let right = b.bytes else {return a.bytes != nil}
                return order == .size ? left > right : left < right
            }
        case .type, .reverseType:
            if a.kind != b.kind {
                if a.kind == .folder || b.kind == .folder {return a.kind == .folder}
                return order.descending ? a.kind.rawValue > b.kind.rawValue : a.kind.rawValue < b.kind.rawValue
            }
            if a.kind != .folder && a.ext != b.ext {return order.descending ? a.ext > b.ext : a.ext < b.ext}
        case .oldest: if a.modified != b.modified {return a.modified < b.modified}
        case .date,.best: if a.modified != b.modified {return a.modified > b.modified}
        }
        if order != .best && a.key != b.key {
            let comparison = a.key.localizedStandardCompare(b.key)
            if comparison != .orderedSame {return comparison == .orderedAscending}
        }
        return a.path < b.path
    }

    func firstNames(in index:[Entry],limit:Int) throws -> (rows:[Entry],paths:Set<String>?) {
        var top=[(Int,Entry)]()
        var paths:Set<String>? = order == .best || exact || scope == .name ? nil : []
        guard limit>0 else {return ([],nil)}
        if scope == .content && !exact && !phrase.isEmpty {return ([],nil)}
        for (i,item) in index.enumerated() {
            if i%1024 == 0 {try Task.checkCancellation()}
            guard let score=rank(item) else {continue}
            paths?.insert(item.path)
            let group=order == .best ? score:0
            var pos=top.count
            while pos>0 {
                let last=top[pos-1]
                guard group<last.0 || (group==last.0 && precedes(item,last.1)) else {break}
                pos-=1
            }
            if pos<limit {
                if top.count==limit {top.removeLast()}
                top.insert((group,item),at:pos)
            }
        }
        return (top.map(\.1),paths)
    }

    func results(in index: [Entry]) throws -> [Entry] {
        if scope == .content && !exact && !phrase.isEmpty {try Task.checkCancellation();return []}
        var groups = Array(repeating: [Entry](), count: 7)
        for (i, entry) in index.enumerated() {
            if i % 1024 == 0 { try Task.checkCancellation() }
            if let rank = rank(entry) { groups[order == .best ? rank : 0].append(entry) }
        }
        var result: [Entry] = []
        result.reserveCapacity(groups.reduce(0) { $0 + $1.count })
        for var group in groups where !group.isEmpty {
            var comparisons = 0
            try group.sort { a, b in
                comparisons += 1
                if comparisons % 4096 == 0 { try Task.checkCancellation() }
                return precedes(a,b)
            }
            result.append(contentsOf: group)
        }
        return result
    }
}

enum Scope: String, CaseIterable {
    case both = "Nombre y contenido", name = "Solo nombre", content = "Solo contenido"
}
struct Passage: Equatable {
    let snippet: String
    let page: Int
    let matches: [String]
}
let stopwords: Set<String> = ["de","la","el","los","las","del","en","un","una","y","para","por","con"]
func terms(_ text: String) -> [String] {
    text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
}
func fuzzyEligible(_ s: String) -> Bool {
    (4...48).contains(s.utf8.count) && s.allSatisfy(\.isLetter)
}
// One insertion, omission, substitution or adjacent transposition.
func nearby(_ a: String, _ b: String) -> Bool {
    let x = a.utf8.count, y = b.utf8.count
    guard abs(x-y) <= 1 else {return false}
    if x > y {return nearby(b,a)}
    return nearbyBytes(Array(a.utf8), Array(b.utf8))
}

// Núcleo sobre bytes: los recorridos calientes reutilizan los bytes ya preparados.
func nearbyBytes(_ a: Array<UInt8>, _ b: Array<UInt8>) -> Bool {
    let x = a.count, y = b.count
    guard abs(x-y) <= 1 else {return false}
    if x > y {return nearbyBytes(b,a)}
    var i = 0
    while i < x && a[i] == b[i] {i += 1}
    if i == x {return true}
    if x < y {return a[i...].elementsEqual(b[(i+1)...])}
    if a[(i+1)...].elementsEqual(b[(i+1)...]) {return true}
    return i+1 < x && a[i] == b[i+1] && a[i+1] == b[i] && a[(i+2)...].elementsEqual(b[(i+2)...])
}

// Compara la longitud antes de construir los bytes del token.
func nearbyPrepared(_ key: Array<UInt8>, _ token: String) -> Bool {
    guard abs(key.count - token.utf8.count) <= 1 else {return false}
    return nearbyBytes(key, Array(token.utf8))
}
