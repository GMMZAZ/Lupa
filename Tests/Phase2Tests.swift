import Foundation
import SQLite3

@main struct Phase2Tests {
    static func main() async throws {
        let fm=FileManager.default
        let base=URL(fileURLWithPath:"/private/tmp").appendingPathComponent(UUID().uuidString)
        let root=base.appendingPathComponent("root"),folder=root.appendingPathComponent("nested")
        let path=base.appendingPathComponent("cache.sqlite")
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:base)}
        LocalIndex.directory=base.appendingPathComponent("cache")
        let db=try LocalIndex(path)
        for i in 0..<90 {
            let file=folder.appendingPathComponent((i%3==0 ? "informe":"texto")+"\(i).txt")
            try Data("informe electromagnetismo \(i%4)".utf8).write(to:file)
            try fm.setAttributes([.modificationDate:Date(timeIntervalSince1970:1700000000+Double(i%3))],ofItemAtPath:file.path)
        }
        var report=try Scanner.combined([root,folder],hidden:false,excluded:[])
        precondition(report.entries.count==91)
        var token=try db.sync(report.entries,ocr:false){_,_ in}
        var comparisons=0
        for order in Order.allCases {
            for scope in Scope.allCases {
                for input in ["informe","electromagnetsmo","texto","informe tipo:txt","tipo:pdf","texto1.txt",""] {
                    let q=Query.interpret(input,order:order,scope:scope,exact:input=="texto1.txt")
                    let rows=try Model.content(q,path:path,index:report.entries,names:q.results(in:report.entries))
                    for limit in 4...6 {
                        let quick=try Model.quick(q,path:path,index:report.entries,limit:limit)
                        precondition(quick.map(\.path)==rows.prefix(limit).map(\.path))
                        precondition(quick.map(\.passage)==rows.prefix(limit).map(\.passage))
                        comparisons+=1
                    }
                }
            }
        }
        print("OK panel",comparisons)
        var large=report.entries+(0..<2048).map {Entry(path:"/fake/\($0).md")}
        let query=Query("electromagnetismo")
        let lookup=PathLookup()
        let reference=try Model.content(query,path:path,index:large,names:[])
        for _ in 0..<3 {
            let actual=try Model.content(query,path:path,index:large,names:[],lookup:lookup)
            precondition(actual.map(\.path)==reference.map(\.path))
        }
        var changed=reference[0]
        changed.modified=Date.distantFuture
        large.append(changed)
        let fresh=try Model.content(query,path:path,index:large,names:[],lookup:PathLookup())
        precondition(fresh.map(\.path)==reference.dropFirst().map(\.path))
        let excluded=try Scanner.combined([root,folder],hidden:false,excluded:[folder.path])
        precondition(excluded.entries.isEmpty)
        print("OK revisión, fechas, duplicados y exclusiones")
        func update(_ paths:[URL]) throws {
            report=try Scanner.update(report,paths:Set(paths.map(\.path)),root:root,hidden:false,excluded:[])
            precondition(report.delta != nil)
            token=try db.sync(report.entries,ocr:false,base:token,delta:report.delta){_,_ in}
            let cached=try db.cached()
            precondition(cached.map(\.path).sorted()==report.entries.map(\.path).sorted())
            let expected=try Scanner.scan(root,hidden:false)
            precondition(expected.entries.map(\.path).sorted()==cached.map(\.path).sorted())
        }
        let old=folder.appendingPathComponent("texto1.txt"),new=folder.appendingPathComponent("renamed.txt")
        try fm.moveItem(at:old,to:new)
        try update([old,new])
        try Data("especialísima".utf8).write(to:new)
        try update([new])
        let hits=try db.matches(Query("especialisima"))
        precondition(hits.map(\.path)==[new.path])
        try fm.removeItem(at:new)
        try update([new])
        let stale=try db.matches(Query("especialisima"))
        precondition(stale.isEmpty)
        let other=try LocalIndex(base.appendingPathComponent("empty.sqlite"))
        try other.sync(report.entries,ocr:false,base:token,delta:report.delta){_,_ in}
        let restored=try other.cached()
        precondition(restored.count==report.entries.count)
        try db.sync([],ocr:false){_,_ in}
        let pending=report.entries
        let task=Task.detached {
            try LocalIndex(path).sync(pending,ocr:false){pos,total in
                if pos==0 && total>0 {withUnsafeCurrentTask{$0?.cancel()}}
            }
        }
        do {_ = try await task.value;fatalError("no canceló")} catch is CancellationError {}
        try update([new])
        let recovered=try db.matches(Query("electromagnetismo"))
        precondition(recovered.count==89)
        try fm.removeItem(at:folder)
        let removed=try Scanner.update(report,paths:[folder.path],root:root,hidden:false,excluded:[])
        precondition(removed.delta==nil)
        let full=try Scanner.combined([root],hidden:false,excluded:[])
        try db.sync(full.entries,ocr:false){_,_ in}
        let afterRemoval=try db.matches(Query("electromagnetismo"))
        precondition(afterRemoval.isEmpty)
        var conn:OpaquePointer?
        precondition(sqlite3_open(path.path,&conn)==SQLITE_OK)
        defer {sqlite3_close(conn)}
        precondition(sqlite3_exec(conn,"INSERT INTO pages(pages) VALUES('integrity-check')",nil,nil,nil)==SQLITE_OK)
        var stmt:OpaquePointer?
        precondition(sqlite3_prepare_v2(conn,"PRAGMA integrity_check",-1,&stmt,nil)==SQLITE_OK)
        defer {sqlite3_finalize(stmt)}
        precondition(sqlite3_step(stmt)==SQLITE_ROW && String(cString:sqlite3_column_text(stmt,0))=="ok")
        print("OK incremental, recuperación, SQLite y FTS5")
    }
}