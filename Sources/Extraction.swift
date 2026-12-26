import AppKit
import PDFKit
import Vision

struct Page {
    let number: Int
    let body: String
}

enum Extraction {
    static func supported(_ item: Entry, ocr: Bool) -> Bool {
        guard item.kind != .folder, let size = item.bytes, size > 0 else {return false}
        switch item.ext {
        case "pdf":return size <= 150_000_000
        case "docx","pptx","xlsx","odt","ods","odp":return size <= 32_000_000
        case "txt","md","markdown","rtf","csv","tex","log","tsv","srt":return size <= 4_000_000
        case "jpg","jpeg","png","tif","tiff","heic","bmp","webp":return ocr && size <= 32_000_000
        default:return item.kind == .code && size <= 1_000_000
        }
    }

    static func read(_ item: Entry, ocr: Bool, pageLimit: Int = 500) -> [Page] {
        let url = item.url
        guard supported(item,ocr:ocr), url.resolvingSymlinksInPath().standardizedFileURL.path == url.standardizedFileURL.path,
              let data = try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.ubiquitousItemDownloadingStatusKey]),
              data.isRegularFile == true, data.isSymbolicLink != true, data.ubiquitousItemDownloadingStatus != .notDownloaded else {return []}
        if item.ext == "pdf" {
            guard let doc = PDFDocument(url:url), !doc.isLocked, doc.allowsCopying else {return []}
            var result: [Page] = [], bytes = 0
            for index in 0..<min(doc.pageCount,pageLimit) {
                if Task.isCancelled || bytes > 4_000_000 {break}
                autoreleasepool {
                    guard let page = doc.page(at:index) else {return}
                    var text = page.string?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
                    if text.isEmpty && ocr {
                        let thumb = page.thumbnail(of:NSSize(width:1500,height:1800),for:.mediaBox)
                        if let cg = thumb.cgImage(forProposedRect:nil,context:nil,hints:nil) {
                            text = recognize(VNImageRequestHandler(cgImage:cg))
                        }
                    }
                    if !text.isEmpty {
                        let body = String(text.prefix(160_000))
                        bytes += body.utf8.count
                        result.append(Page(number:index+1,body:body))
                    }
                }
            }
            return result
        }
        let text: String
        switch item.ext {
        case "docx","pptx","xlsx","odt","ods","odp":
            text = OfficeText.read(url)
        case "rtf":
            guard let bytes = try? Data(contentsOf:url), let rich = NSAttributedString(rtf:bytes,documentAttributes:nil) else {return []}
            text = rich.string
        case "jpg","jpeg","png","tif","tiff","heic","bmp","webp":
            guard let src = CGImageSourceCreateWithURL(url as CFURL,nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src,0,[
                    kCGImageSourceCreateThumbnailFromImageAlways:true,
                    kCGImageSourceCreateThumbnailWithTransform:true,
                    kCGImageSourceThumbnailMaxPixelSize:2400] as CFDictionary) else {return []}
            text = recognize(VNImageRequestHandler(cgImage:cg))
        default:
            guard let bytes = try? Data(contentsOf:url), !bytes.prefix(1024).contains(0) else {return []}
            text = String(data:bytes,encoding:.utf8) ?? String(data:bytes,encoding:.isoLatin1) ?? ""
        }
        return text.isEmpty ? [] : [Page(number:0,body:text)]
    }

    private static func recognize(_ handler: VNImageRequestHandler) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["es-ES","en-US"]
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        do {try handler.perform([request])} catch {return ""}
        return request.results?.compactMap{$0.topCandidates(1).first?.string}.joined(separator:"\n") ?? ""
    }
}

// Read only XML text nodes. No files are unpacked to disk and no macros are run.
private final class OfficeText: NSObject, XMLParserDelegate {
    var text = ""
    var reading = false
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String:String]) {
        if ["w:t","a:t","t","text:p","text:h"].contains(name) {reading=true}
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if reading {text.append(string)}
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if ["w:t","a:t","t","text:p","text:h"].contains(name) {reading=false; text.append(" ")}
    }
    static func read(_ url: URL) -> String {
        let pattern: String
        switch url.pathExtension.lowercased() {
        case "docx":pattern = "word/document.xml"
        case "pptx":pattern = "ppt/slides/slide*.xml"
        case "xlsx":pattern = "xl/sharedStrings.xml"
        default:pattern = "content.xml"
        }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath:"/usr/bin/unzip")
        process.arguments = ["-p",url.path,pattern]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {try process.run()} catch {return ""}
        var data = Data()
        while let block = try? pipe.fileHandleForReading.read(upToCount:65536), !block.isEmpty {
            if Task.isCancelled || data.count > 12_000_000 {
                process.terminate()
                try? pipe.fileHandleForReading.close()
                process.waitUntilExit()
                return ""
            }
            data.append(block)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0, let xml = String(data:data,encoding:.utf8), !xml.contains("<!DOCTYPE") else {return ""}
        let clean = xml.replacingOccurrences(of:#"<\?xml[^>]+\?>"#,with:"",options:.regularExpression)
        let parser = XMLParser(data:Data(("<root>"+clean+"</root>").utf8))
        let delegate = OfficeText()
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        return parser.parse() ? String(delegate.text.prefix(2_000_000)) : ""
    }
}
