import SwiftUI
import PDFKit
import AVFoundation
import ImageIO

struct FileFacts {
    struct Field: Identifiable {
        let id: String
        let text: String
    }
    var general = [Field]()
    var details = [Field]()
    var permissions = [Field]()
    var size = ""
    var isDirectory = false
    var warning: String?

    static func formattedSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func read(_ entry: Entry) async throws -> FileFacts {
        let url = entry.url
        let attrs = try FileManager.default.attributesOfItem(atPath: entry.path)
        let info = try url.resourceValues(forKeys: [.localizedTypeDescriptionKey, .creationDateKey,
            .contentModificationDateKey, .addedToDirectoryDateKey, .fileSizeKey,
            .totalFileAllocatedSizeKey, .isUserImmutableKey, .tagNamesKey, .ubiquitousItemDownloadingStatusKey])
        var facts = FileFacts()
        facts.isDirectory = attrs[.type] as? FileAttributeType == .typeDirectory
        func field(_ name: String, _ text: String?) {
            if let text, !text.isEmpty { facts.general.append(Field(id: name, text: text)) }
        }
        func detail(_ name: String, _ text: String?) {
            if let text, !text.isEmpty { facts.details.append(Field(id: name, text: text)) }
        }
        let date = DateFormatter()
        date.locale = Locale(identifier: "es_ES")
        date.dateStyle = .long
        date.timeStyle = .medium
        field("Clase", info.localizedTypeDescription ?? entry.kind.rawValue)
        if !facts.isDirectory, let length = info.fileSize {
            facts.size = formattedSize(Int64(length))
            field("Tamaño", "\(length.formatted()) bytes")
            if let space = info.totalFileAllocatedSize { field("En disco", formattedSize(Int64(space))) }
        }
        field("Ubicación", entry.parent)
        field("Creación", info.creationDate.map(date.string))
        field("Modificación", info.contentModificationDate.map(date.string))
        field("Añadido", info.addedToDirectoryDate.map(date.string))
        let metadata = NSMetadataItem(url: url)
        if let used = metadata?.value(forAttribute: NSMetadataItemLastUsedDateKey) as? Date {
            field("Última apertura", date.string(from: used))
        }
        field("Etiquetas", info.tagNames?.joined(separator: ", "))
        if let locked = info.isUserImmutable { field("Bloqueado", locked ? "Sí" : "No") }
        if let mask = (attrs[.posixPermissions] as? NSNumber)?.intValue {
            let names = [attrs[.ownerAccountName] as? String ?? "Propietario",
                         attrs[.groupOwnerAccountName] as? String ?? "Grupo", "Otros"]
            for i in 0...2 {
                let mode = (mask >> (6 - i*3)) & 7
                var access = [String]()
                if mode & 4 != 0 { access.append("lectura") }
                if mode & 2 != 0 { access.append("escritura") }
                if mode & 1 != 0 { access.append(facts.isDirectory ? "acceso" : "ejecución") }
                let role = ["Propietario", "Grupo", "Otros"][i]
                let text = access.isEmpty ? "Sin acceso" : access.joined(separator: ", ")
                facts.permissions.append(Field(id: role, text: i == 2 ? text : names[i] + " · " + text))
            }
        }
        try Task.checkCancellation()
        if info.ubiquitousItemDownloadingStatus == .notDownloaded {
            facts.warning = "Solo en iCloud. Los detalles locales no están disponibles."
            facts.isDirectory = false
            return facts
        }
        if attrs[.type] as? FileAttributeType == .typeSymbolicLink {
            detail("Original", url.resolvingSymlinksInPath().path)
            return facts
        }
        if entry.kind != .folder && entry.ext != "app",
           let app = NSWorkspace.shared.urlForApplication(toOpen: url) {
            detail("Abrir con", FileManager.default.displayName(atPath: app.path))
        }
        detail("Comentarios", metadata?.value(forAttribute: NSMetadataItemFinderCommentKey) as? String)
        if entry.ext == "app", let bundle = Bundle(path: entry.path) {
            detail("Versión", bundle.infoDictionary?["CFBundleShortVersionString"] as? String)
            detail("Identificador", bundle.bundleIdentifier)
        } else if entry.kind == .image, let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let meta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString:Any] {
            if let w = meta[kCGImagePropertyPixelWidth] as? Int, let h = meta[kCGImagePropertyPixelHeight] as? Int {
                let rotated = (meta[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
                detail("Dimensiones", rotated ? "\(h) × \(w) px" : "\(w) × \(h) px")
            }
            detail("Color",meta[kCGImagePropertyColorModel] as? String)
            detail("Perfil",meta[kCGImagePropertyProfileName] as? String)
            detail("Cámara",(meta[kCGImagePropertyTIFFDictionary] as? [CFString:Any])?[kCGImagePropertyTIFFModel] as? String)
        } else if entry.ext == "pdf", let pdf = PDFDocument(url: url) {
            if pdf.isLocked { detail("PDF", "Protegido con contraseña") }
            else {
                detail("Páginas",String(pdf.pageCount))
                detail("Autor",pdf.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String)
                detail("Título",pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)
            }
        } else if entry.kind == .video || entry.kind == .audio {
            detail("Códecs", (metadata?.value(forAttribute: NSMetadataItemCodecsKey) as? [String])?.joined(separator: ", "))
            let asset = AVURLAsset(url: url)
            if let seconds = try? await asset.load(.duration).seconds, seconds.isFinite, seconds >= 0 {
                let s = Int(seconds.rounded())
                detail("Duración",String(format:"%d:%02d:%02d",s/3600,(s/60)%60,s%60))
            }
            if entry.kind == .video, let track = try? await asset.loadTracks(withMediaType: .video).first,
               let size = try? await track.load(.naturalSize), let transform = try? await track.load(.preferredTransform) {
                let display = size.applying(transform)
                detail("Dimensiones","\(Int(abs(display.width))) × \(Int(abs(display.height))) px")
            }
        }
        return facts
    }

    mutating func measure(_ url: URL) async throws {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]
        var incomplete = false
        guard let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys),
            errorHandler: { _,_ in incomplete = true; return !Task.isCancelled }) else {
            warning = "No se pudo calcular el tamaño."; return
        }
        var count = 0, bytes: Int64 = 0
        while let child = walker.nextObject() as? URL {
            try Task.checkCancellation()
            guard let item = try? child.resourceValues(forKeys: keys) else { incomplete = true; continue }
            if item.isRegularFile == true && item.isSymbolicLink != true {
                count += 1
                bytes += Int64(item.fileSize ?? 0)
            }
        }
        size = (incomplete ? "≥ " : "") + Self.formattedSize(bytes)
        general.insert(Field(id:"Contenido",text:"\(count.formatted()) archivos · \(bytes.formatted()) bytes"), at:1)
        if incomplete { warning = "Recuento parcial. Algunos elementos no se pudieron leer." }
    }
}

final class InfoState: ObservableObject {
    @Published var facts: FileFacts?
    @Published var error: String?
    var task: Task<Void,Never>?
    func load(_ entry: Entry) {
        task?.cancel()
        task = Task(priority: .utility) { @MainActor [weak self] in
            do {
                var facts = try await FileFacts.read(entry)
                try Task.checkCancellation()
                self?.facts = facts
                if facts.isDirectory {
                    try await facts.measure(entry.url)
                    try Task.checkCancellation()
                    self?.facts = facts
                }
            } catch is CancellationError {} catch {
                self?.error = error.localizedDescription
            }
        }
    }
    deinit { task?.cancel() }
}

struct FileInfoView: View {
    let entry: Entry
    @ObservedObject var state: InfoState
    func fields(_ title: String, _ rows: [FileFacts.Field]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.headline)
            ForEach(rows) { field in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(field.id).foregroundStyle(.secondary).frame(width: 105, alignment: .trailing)
                    Text(field.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }.font(.callout)
            }
        }.padding(.vertical, 4)
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ResultIcon(entry:entry,hidden:false).frame(width:44,height:44)
                Text(entry.name).font(.headline).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                Spacer(minLength: 0)
                if let facts = state.facts {
                    Text(facts.size.isEmpty && facts.isDirectory ? "Calculando…" : facts.size).foregroundStyle(.secondary).fixedSize()
                }
            }.padding(16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let error = state.error { Text(error) }
                    else if let facts = state.facts {
                        if let warning = facts.warning { Text(warning).foregroundStyle(.secondary) }
                        fields("General",facts.general)
                        if !facts.details.isEmpty { Divider(); fields("Más información",facts.details) }
                        if !facts.permissions.isEmpty { Divider(); fields("Permisos POSIX",facts.permissions) }
                    } else { ProgressView().controlSize(.small) }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(16)
            }
            Divider()
            HStack {
                Button("Copiar ruta") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(entry.path,forType:.string)
                }
                Spacer()
                Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
            }.padding(12)
        }.frame(minWidth:380,minHeight:350)
         .background(Color(nsColor: .windowBackgroundColor))
    }
}
