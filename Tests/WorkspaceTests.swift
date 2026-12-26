import SwiftUI
import AppKit

@main
struct WorkspaceTests {
    static func wait(_ message:String,_ predicate:()->Bool) {
        let until=Date().addingTimeInterval(10)
        repeat {
            RunLoop.main.run(until:Date().addingTimeInterval(0.025))
            if predicate() {return}
        } while Date()<until
        fatalError(message)
    }
    static func capture(_ w:NSWindow,_ name:String) throws {
        let view=w.contentView!
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:bitmap)
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/\(name)250.png"))
    }
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let fm=FileManager.default
        let fixture=URL(fileURLWithPath:fm.currentDirectoryPath,isDirectory:true).appendingPathComponent("build/workspace-\(UUID())",isDirectory:true)
        let root=fixture.appendingPathComponent("Material",isDirectory:true)
        let photos=root.appendingPathComponent("Fotos",isDirectory:true)
        let other=fixture.appendingPathComponent("Física",isDirectory:true)
        let backup=fixture.appendingPathComponent("Química",isDirectory:true)
        let nested=photos.appendingPathComponent("Vacaciones/Verano",isDirectory:true)
        for folder in [nested,other,backup] {try fm.createDirectory(at:folder,withIntermediateDirectories:true)}
        defer {try? fm.removeItem(at:fixture)}
        LocalIndex.directory=fixture.appendingPathComponent("Cache")
        func write(_ text:String,_ url:URL) throws {try Data(text.utf8).write(to:url)}
        func entries(_ dir:URL) throws -> [Entry] {try Scanner.scan(dir,hidden:false,direct:true).entries.sorted{$0.name<$1.name}}
        try write("Uno",photos.appendingPathComponent("Notas.txt"))
        try write("Dos",nested.appendingPathComponent("Notas.txt"))
        try write("Oculto",nested.appendingPathComponent(".privado"))
        try fm.createSymbolicLink(at:nested.appendingPathComponent("Enlace"),withDestinationURL:other)
        let first=try entries(root)
        let flat=try BatchPlan.create(WorkspaceRequest(action:.flatten,items:first,base:root),recipe:NameRecipe(),ocr:false,topics:[],excluded:[])
        precondition(flat.changes.count==1 && flat.changes[0].destination.lastPathComponent=="Notas 2.txt")
        let flattened=flat.apply()
        precondition(flattened.completed==1 && !SmartReport.empty(nested))
        precondition(Files.undoGroup(flattened.records[0]).completed==1)
        let restored=try Data(contentsOf:nested.appendingPathComponent("Notas.txt"))
        precondition(restored==Data("Dos".utf8))
        try write("Física. Campo eléctrico y ley de Coulomb. Ejercicios de física.",root.appendingPathComponent("sidubsvi.txt"))
        try write("Contrato de alquiler de una vivienda",root.appendingPathComponent("Alquiler.txt"))
        try write("Otro",root.appendingPathComponent("Unidad 001.txt"))
        let chosen=try entries(root).filter{$0.kind == .document && !$0.name.hasPrefix("Unidad")}
        precondition(SmartTitle.suggest(chosen[1],ocr:false,topics:[]).contains("campo eléctrico"))
        let recipe=NameRecipe(mode:.numbered,first:"Unidad")
        let rename=try BatchPlan.create(WorkspaceRequest(action:.rename,items:chosen,base:root),recipe:recipe,ocr:false,topics:[],excluded:[])
        precondition(rename.changes.map{$0.destination.lastPathComponent}==["Unidad 001 2.txt","Unidad 002.txt"])
        let renamed=rename.apply()
        precondition(renamed.completed==2)
        precondition(Files.undoGroup(OperationRecord.group(renamed.records)!).completed==2)
        let group=try BatchPlan.create(WorkspaceRequest(action:.group,items:chosen,base:root),recipe:NameRecipe(first:"Grupo"),ocr:false,topics:[],excluded:[])
        let grouped=group.apply()
        precondition(grouped.completed==2)
        var record=OperationRecord.group(grouped.records)!
        record.createdFolder=grouped.createdFolder
        record.createdInode=grouped.createdInode
        precondition(Files.undoGroup(record).completed==2 && !fm.fileExists(atPath:grouped.createdFolder!))
        try write("No sobrescribir",rename.changes[0].destination)
        let conflict=rename.apply()
        precondition(conflict.failures==1 && conflict.completed==1)
        precondition(Files.undoGroup(conflict.records[0]).completed==1)
        let original=try Data(contentsOf:rename.changes[0].destination)
        precondition(original==Data("No sobrescribir".utf8))
        print("OK · lotes, nombres sugeridos, colisiones, agrupación, extracción, enlaces, ocultos y deshacer")
        let places=try DestinationSearch.folders(roots:[fixture],blocked:[photos.path],excluded:[backup.path])
        precondition(places.contains{$0.path==other.path} && !places.contains{$0.path.hasPrefix(photos.path) || $0.path==backup.path})
        let learned=DestinationSearch.suggestions(for:chosen[0],history:[OperationRecord(date:Date(),old:"/temp/Alquiler 2.txt",new:other.path+"/Alquiler 2.txt",action:"Mover",inode:nil)])
        precondition(learned.first?.path==other.path)
        let custom=CustomTopic(name:"Patinaje",words:"patines, rueda",directory:other.path)
        precondition(CustomTopic.classify("Limpieza de los patines y la rueda",name:"Doc",custom:[custom])?.name=="Patinaje")
        precondition(CustomTopic.classify("Número de factura 302 · IVA 21 %",name:"Doc",custom:[])?.name=="Facturas")
        let total=try SmartReport.scan(.storage,root:root,excluded:[],age:30)
        precondition(total.blocks.first(where:{$0.entry.path==photos.path})?.size==6)
        let frames=StorageBlock.layout(total.blocks,in:CGRect(x:0,y:0,width:400,height:300))
        precondition(abs(frames.reduce(0){$0+$1.height*$1.width}-120000)<0.001)
        for (i,size) in [120,160,130].enumerated() {
            let pixels=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            for y in 0..<size {
                for x in 0..<size {
                    let p=pixels.bitmapData!+pixels.bytesPerRow*y+x*4
                    p[0]=i==2 ? 10:UInt8(x*240/size)
                    p[1]=i==2 ? 250:UInt8(y*180/size)
                    p[2]=130;p[3]=255
                }
            }
            try pixels.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent("Captura de pantalla \(i).png"))
        }
        let similar=try SmartReport.scan(.similar,root:root,excluded:[],age:30)
        precondition(similar.plans.count==1 && similar.plans.first?.keeper != nil)
        let future=Date().addingTimeInterval(86400*40)
        let screens=try SmartReport.scan(.screens,root:root,excluded:[],age:30,now:future)
        precondition(screens.plans.count==3)
        try write("prueba",root.appendingPathComponent("Prueba.dmg"))
        precondition(SmartReport.installedApp(for:"Lupa-2.5-arm64.dmg",in:["Lupa.app"])=="Lupa.app")
        let installers=try SmartReport.scan(.installers,root:root,excluded:[],age:30,now:future)
        precondition(installers.plans.count==1)
        let empty=try SmartReport.scan(.empty,root:fixture,excluded:[],age:30)
        precondition(empty.plans.count==2)
        try write("nuevo",empty.plans[0].entry.url.appendingPathComponent(".oculto"))
        let guarded=SmartReport.apply([empty.plans[0]],mode:.empty)
        precondition(guarded.failures==1)
        print("OK · destinos, historial, temas, mapa, fotos de distinta resolución, capturas, instaladores y carpetas vacías")
        let model=Model(defaults:nil,sources:[fixture])
        model.style.accent = .custom
        model.style.customRGB=0x9322AA
        model.shiftFavorite(Place.apps.id,1)
        precondition(model.orderedFavorites[1].id==Place.apps.id)
        let encoded=try JSONEncoder().encode(model.style)
        let decoded=try JSONDecoder().decode(LayoutOptions.self,from:encoded)
        precondition(decoded==model.style)
        model.style=LayoutOptions()
        let controller=App(model:model)
        controller.makeWindow()
        let window=controller.window!
        window.setFrameOrigin(NSPoint(x:-20000,y:-20000))
        window.orderFrontRegardless()
        model.navigate(root)
        wait("inicio") { !model.searching && !model.busy && model.table?.numberOfRows==9 }
        let docIndex=model.matches.firstIndex(where:{$0.name=="sidubsvi.txt"})!
        model.selectResults([docIndex])
        model.style.accent = .violet
        model.style.preview=true
        model.style.compact=true
        wait("vista previa") {model.selectionInfo.item?.name=="sidubsvi.txt" && model.table?.rowHeight==38}
        model.selectResults([docIndex-1])
        wait("vista previa distinta") {model.selectionInfo.item?.name==model.matches[docIndex-1].name}
        model.toggleSplit(at:other)
        let peer=model.second!
        wait("segundo panel") {peer.table?.window === window && model.table?.window === window && !peer.busy && !peer.searching}
        peer.activatePane()
        precondition(model.activePane === peer)
        FolderMarks.shared.set(FolderMark(),items:first,defaults:nil)
        model.style.tileWidth=142
        model.showGrid=true
        wait("cuadrícula") {model.grid?.item(at:IndexPath(item:0,section:0)) != nil}
        model.activatePane()
        model.selectResults([0])
        RunLoop.main.run(until:Date().addingTimeInterval(0.5))
        try capture(window,"Split")
        model.style.stacked=true
        model.style.preview=false
        model.style.searchOnTop=false
        wait("paneles apilados") {peer.table?.window === window && model.grid?.window === window}
        try capture(window,"Stack")
        model.toggleSplit()
        model.showGrid=false
        model.style=LayoutOptions()
        wait("lista") {model.table?.window === window && model.table?.numberOfRows==9}
        model.present(.settings)
        wait("personalización") {window.attachedSheet != nil}
        RunLoop.main.run(until:Date().addingTimeInterval(0.4))
        try capture(window.attachedSheet!,"Settings")
        model.sheet=nil
        wait("cerrar") {window.attachedSheet==nil}
        for action in [WorkspaceAction.move,.group,.flatten,.rename,.decorate,.topics,.smart] {
            model.present(action,items:first)
            wait("abrir "+action.rawValue){window.attachedSheet != nil}
            RunLoop.main.run(until:Date().addingTimeInterval(0.4))
            try capture(window.attachedSheet!,action==(.smart) ? "Smart":action==(.decorate) ? "Mark":action==(.move) ? "Move":"Sheet")
            model.sheet=nil
            wait("cerrar "+action.rawValue){window.attachedSheet==nil}
        }
        model.forget()
        window.orderOut(nil)
        withExtendedLifetime(controller){}
        print("OK · dos paneles, distribución, cambios de selección, temas visuales y todas las hojas")
    }
}
