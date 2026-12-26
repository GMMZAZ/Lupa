import AppKit
import ImageIO

enum SmartMode:String,CaseIterable {
    case storage="Espacio",similar="Fotos similares",screens="Capturas",installers="Instaladores",empty="Vacías",desktop="Escritorio"
    var help:String {
        switch self {
        case .similar:return "Compara miniaturas locales por forma y color. Revisa ambas fotos, pueden ser diferentes."
        case .empty:return "Solo se proponen carpetas completamente vacías, incluidos los archivos ocultos."
        case .desktop:return "Sugiere agrupar los archivos sueltos del Escritorio en carpetas por tipo."
        case .screens:return "Busca capturas por el nombre que asigna macOS y por antigüedad."
        case .installers:return "Busca DMG, PKG y MPKG antiguos. La fecha no garantiza que ya los hayas instalado."
        case .storage:return "El mapa muestra el tamaño lógico de los archivos visibles. Pulsa una carpeta para explorarla."
        }
    }
}
struct StorageBlock:Identifiable {
    let entry:Entry
    let size:Int
    var id:String {entry.path}
    var label:String {ByteCountFormatter.string(fromByteCount:Int64(size),countStyle:.file)}
    static func summarize(_ items:[Entry],root:URL) throws ->[StorageBlock] {
        let direct=items.filter{$0.parent==root.path}
        var totals=[String:Int]()
        let prefix=root.path=="/" ? "/":root.path+"/"
        for (i,item) in items.enumerated() {
            if i%1024==0 {try Task.checkCancellation()}
            guard let size=item.bytes,size>0,item.path.hasPrefix(prefix),
                  let component=item.path.dropFirst(prefix.count).split(separator:"/",maxSplits:1).first else {continue}
            totals[prefix+component,default:0]+=size
        }
        return direct.compactMap { item in
            guard let size=totals[item.path] else {return nil}
            return StorageBlock(entry:item,size:size)
        }.sorted{$0.size>$1.size}
    }
    static func layout(_ blocks:[StorageBlock],in box:CGRect)->[CGRect] {
        guard blocks.count>1 else {return blocks.isEmpty ? []:[box]}
        let total=blocks.reduce(0){$0+$1.size}
        var weight=0,split=0
        for item in blocks.dropLast() {
            weight+=item.size
            split+=1
            if weight>=total/2 {break}
        }
        let wide=box.width>=box.height
        let ratio=CGFloat(weight)/CGFloat(max(total,1))
        let parts=box.divided(atDistance:(wide ? box.width:box.height)*ratio,from:wide ? .minXEdge:.minYEdge)
        return layout(Array(blocks.prefix(split)),in:parts.slice)+layout(Array(blocks.dropFirst(split)),in:parts.remainder)
    }
}

struct VisualPrint {
    let pattern:UInt64
    let pixels:[UInt8]
    let ratio:Double
    static func read(_ entry:Entry)->VisualPrint? {
        guard Files.eligible(entry), let src=CGImageSourceCreateWithURL(entry.url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
              let image=CGImageSourceCreateThumbnailAtIndex(src,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceThumbnailMaxPixelSize:128] as CFDictionary),
              min(image.width,image.height)>=12 else {return nil}
        var bytes=[UInt8](repeating:0,count:9*8*4)
        let success=bytes.withUnsafeMutableBytes { raw->Bool in
            guard let cg=CGContext(data:raw.baseAddress,width:9,height:8,bitsPerComponent:8,bytesPerRow:36,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return false}
            cg.interpolationQuality = .high
            cg.draw(image,in:CGRect(x:0,y:0,width:9,height:8))
            return true
        }
        guard success else {return nil}
        func luma(_ k:Int)->Int {Int(bytes[k])*3+Int(bytes[k+1])*6+Int(bytes[k+2])}
        var hash:UInt64=0
        for y in 0..<8 {
            for x in 0..<8 {
                let p=(y*9+x)*4
                if luma(p)>luma(p+4) {hash |= 1 << (y*8+x)}
            }
        }
        return VisualPrint(pattern:hash,pixels:bytes,ratio:Double(image.width)/Double(image.height))
    }
    var buckets:[Int] {(0..<8).map { offset in offset*256+Int((pattern>>(offset*8))&255) }}
    func resembles(_ other:VisualPrint)->Bool {
        guard abs(ratio/other.ratio-1)<0.06,(pattern^other.pattern).nonzeroBitCount<=7 else {return false}
        var error=0
        for i in pixels.indices {
            error+=abs(Int(pixels[i])-Int(other.pixels[i]))
            if error>72*3*13 {return false}
        }
        return true
    }
    static func similar(_ entries:[Entry]) throws -> [Proposal] {
        var index=[Int:[Int]](),samples=[(Entry,VisualPrint)](),found=[Proposal]()
        for entry in entries.filter({$0.kind == .image}).sorted(by:{($0.bytes ?? 0)>($1.bytes ?? 0)}) {
            try Task.checkCancellation()
            guard let print=autoreleasepool(invoking:{read(entry)}) else {continue}
            // At most seven changed bits leave at least one of eight bytes identical.
            var candidates=Set<Int>()
            for bucket in print.buckets {candidates.formUnion((index[bucket] ?? []).suffix(96))}
            if let chosen=candidates.sorted().first(where:{print.resembles(samples[$0].1)}) {
                found.append(Proposal(entry:entry,rule:nil,keeper:samples[chosen].0))
            } else {
                for bucket in print.buckets {index[bucket,default:[]].append(samples.count)}
                samples.append((entry,print))
            }
        }
        return found
    }
}

struct SmartReport {
    var plans=[Proposal]()
    var blocks=[StorageBlock]()
    var warning:String?
    var installedMatches=[String:String]()
    static func installedApp(for file:String,in names:[String])->String? {
        let ignore:Set<String>=["mac","dmg","pkg","macos","arm64","x64","intel","installer","instalador","setup","install","universal","apple","silicon"]
        let stem=(file as NSString).deletingPathExtension
        let key=terms(normalized(stem)).filter{!ignore.contains($0) && !$0.allSatisfy(\.isNumber)}.joined()
        return names.first { name in
            let candidate=terms(normalized((name as NSString).deletingPathExtension)).joined()
            return candidate.count>=3 && candidate==key
        }
    }
    static func empty(_ url:URL)->Bool {
        guard let values=try? url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey]),
              values.isDirectory==true,values.isPackage != true,values.isSymbolicLink != true else {return false}
        var failed=false
        guard let walker=Files.fm.enumerator(at:url,includingPropertiesForKeys:[],options:.skipsSubdirectoryDescendants,
            errorHandler:{_,_ in failed=true;return false}) else {return false}
        return walker.nextObject()==nil && !failed
    }
    static func scan(_ mode:SmartMode,root:URL,excluded:[String],age:Int,now:Date=Date()) throws ->SmartReport {
        guard root.isFileURL,root.path != "/", !excluded.contains(where:{root.path==$0 || root.path.hasPrefix($0+"/")}),
              root.resolvingSymlinksInPath().path==root.path else {throw LupaError("Elige una carpeta accesible y no excluida.")}
        let meta=try root.resourceValues(forKeys:[.isPackageKey,.isDirectoryKey])
        guard meta.isPackage != true, meta.isDirectory == true else {throw LupaError("Elige una carpeta normal.")}
        let report=try Scanner.scan(root,hidden:false,direct:mode == .desktop,excluded:excluded)
        var output=SmartReport(warning:report.firstError)
        let limit=now.addingTimeInterval(-Double(age)*86400)
        switch mode {
        case .storage:output.blocks=try StorageBlock.summarize(report.entries,root:root)
        case .similar:output.plans=try VisualPrint.similar(report.entries)
        case .desktop:output.plans=Files.plans(report.entries,rules:Set(Rule.allCases)).filter {
            guard let path=$0.target?.path else {return false}
            return !excluded.contains(where:{path==$0 || path.hasPrefix($0+"/")})
        }
        default:
            var apps=[String]()
            if mode == .installers {
                for area in [Place.applications,Place.home.appendingPathComponent("Applications")] where !excluded.contains(where:{ area.path==$0 || area.path.hasPrefix($0+"/") }) {
                    apps += ((try? Files.fm.contentsOfDirectory(atPath:area.path)) ?? []).filter{$0.lowercased().hasSuffix(".app")}
                }
            }
            for entry in report.entries {
                try Task.checkCancellation()
                if mode == .empty {
                    guard entry.kind == .folder,!["node_modules","DerivedData"].contains(entry.name),empty(entry.url) else {continue}
                } else {
                    guard max(entry.added ?? entry.modified,entry.modified)<limit,Files.eligible(entry) else {continue}
                    if mode == .screens {
                        guard entry.kind == .image,["captura de pantalla","captura de la pantalla","screenshot","screen shot"].contains(where:{entry.key.hasPrefix($0)}) else {continue}
                    } else {
                        guard ["dmg","mpkg","pkg"].contains(entry.ext) else {continue}
                        output.installedMatches[entry.path]=installedApp(for:entry.name,in:apps)
                    }
                }
                output.plans.append(Proposal(entry:entry,rule:nil,keeper:nil))
            }
        }
        return output
    }
    static func apply(_ plans:[Proposal],mode:SmartMode)->TransferResult {
        var result=TransferResult()
        for plan in plans {
            let item=plan.entry
            do {
                guard mode != .storage,item.url.resolvingSymlinksInPath().path==item.path else {throw LupaError("La ruta ha cambiado.")}
                if mode == .desktop {
                    result.records.append(try Files.apply(plan))
                } else {
                    let info=try item.url.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey])
                    guard info.contentModificationDate==item.modified,
                          mode == .empty ? empty(item.url) : (Files.eligible(item) && info.fileSize==item.bytes) else {
                        throw LupaError("El elemento ha cambiado. Actualiza la lista.")
                    }
                    if mode == .similar {
                        guard let keeper=plan.keeper,keeper.path != item.path,Files.eligible(keeper),
                              let a=VisualPrint.read(item),let b=VisualPrint.read(keeper),a.resembles(b) else {throw LupaError("Las imágenes han cambiado.")}
                    }
                    result.records.append(try Files.move(item.url,to:nil,label:mode.rawValue))
                }
                result.completed+=1
            } catch {result.failed(item.path,error)}
        }
        return result
    }
}

extension Model {
    func refreshDesktop() {
        desktopTask?.cancel()
        guard style.desktop else {desktopPlans=[];return}
        let excluded=excluded
        desktopTask=Task.detached(priority:.utility) { [weak self] in
            guard let report=try? SmartReport.scan(.desktop,root:Place.shortcuts[2].url,excluded:excluded,age:0),!Task.isCancelled else {return}
            DispatchQueue.main.async { [weak self] in
                guard let self,self.style.desktop,self.excluded==excluded else {return}
                self.desktopPlans=report.plans
            }
        }
    }
    func applySmart(_ plans:[Proposal],mode:SmartMode) {
        guard !plans.isEmpty,!transferring else {return}
        sheet=nil
        transferring=true
        Task.detached(priority:.userInitiated) { [weak self] in
            let result=SmartReport.apply(plans,mode:mode)
            DispatchQueue.main.async { [weak self] in
                guard let self else {return}
                if var record=OperationRecord.group(result.records) {
                    record.action=mode.rawValue+" · \(result.completed)"
                    self.record(record)
                }
                self.finishTransfer(result,message:"Completados · \(result.completed)")
            }
        }
    }
}
