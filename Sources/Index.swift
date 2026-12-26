import Foundation
import SQLite3
import CryptoKit

struct LupaError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) {errorDescription=text}
}

private final class Statement {
    let ptr: OpaquePointer
    let db: OpaquePointer
    init(_ db: OpaquePointer, _ sql: String) throws {
        self.db = db
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK, let stmt else {throw LupaError(String(cString:sqlite3_errmsg(db)))}
        ptr = stmt
    }
    deinit {sqlite3_finalize(ptr)}
    func bind(_ values: [String]) {
        sqlite3_reset(ptr)
        for (i,s) in values.enumerated() {
            sqlite3_bind_text(ptr,Int32(i+1),s,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))
        }
    }
    @discardableResult func step() throws -> Bool {
        let code = sqlite3_step(ptr)
        guard code == SQLITE_ROW || code == SQLITE_DONE else {throw LupaError(String(cString:sqlite3_errmsg(db)))}
        return code == SQLITE_ROW
    }
    func text(_ i:Int32) -> String {sqlite3_column_text(ptr,i).map{String(cString:$0)} ?? ""}
}

// Each background task owns its connection. WAL lets searches run as the index grows.
final class LocalIndex {
    static var directory = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("local.guim.Lupa/Index-v2",isDirectory:true)
    static func location(_ root:URL, hidden:Bool, ocr:Bool) -> URL {
        collection(root.path,hidden:hidden,ocr:ocr)
    }
    static func collection(_ name:String,hidden:Bool,ocr:Bool)->URL {
        let id = SHA256.hash(data:Data((name+"|\(hidden)|\(ocr)").utf8)).map{String(format:"%02x",$0)}.joined()
        return directory.appendingPathComponent(id+".sqlite")
    }
    private let db: OpaquePointer
    init(_ path:URL, readOnly:Bool = false) throws {
        if !readOnly {
            try FileManager.default.createDirectory(at:path.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        }
        var conn: OpaquePointer?
        let flags = readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        guard sqlite3_open_v2(path.path,&conn,flags,nil) == SQLITE_OK, let conn else {
            sqlite3_close(conn)
            throw LupaError("No se pudo abrir el índice de Lupa.")
        }
        db = conn
        sqlite3_busy_timeout(db,1800)
        if !readOnly {
            try exec("""
            PRAGMA journal_mode=WAL;
            PRAGMA synchronous=NORMAL;
            CREATE TABLE IF NOT EXISTS files(id INTEGER PRIMARY KEY, path TEXT UNIQUE, folder INTEGER, modified REAL, size INTEGER, added REAL, ready INTEGER DEFAULT 0);
            CREATE VIRTUAL TABLE IF NOT EXISTS pages USING fts5(body, tokenize='unicode61 remove_diacritics 2');
            CREATE VIRTUAL TABLE IF NOT EXISTS vocab USING fts5vocab(pages,row);
            CREATE TABLE IF NOT EXISTS snapshot(id INTEGER PRIMARY KEY, token TEXT, complete INTEGER, ocr INTEGER, n INTEGER);
            CREATE TRIGGER IF NOT EXISTS invalidate_insert AFTER INSERT ON files WHEN (SELECT complete FROM snapshot WHERE id=1)=1 BEGIN DELETE FROM snapshot; END;
            CREATE TRIGGER IF NOT EXISTS invalidate_delete AFTER DELETE ON files WHEN (SELECT complete FROM snapshot WHERE id=1)=1 BEGIN DELETE FROM snapshot; END;
            CREATE TRIGGER IF NOT EXISTS invalidate_update AFTER UPDATE ON files WHEN (SELECT complete FROM snapshot WHERE id=1)=1 BEGIN DELETE FROM snapshot; END;
            """)
        }
    }
    deinit {sqlite3_close(db)}
    private func exec(_ sql:String) throws {
        if sqlite3_exec(db,sql,nil,nil,nil) != SQLITE_OK {throw LupaError(String(cString:sqlite3_errmsg(db)))}
    }
    private func transaction(_ fn:() throws -> Void) throws {
        try exec("BEGIN IMMEDIATE")
        do {try fn();try exec("COMMIT")} catch {try? exec("ROLLBACK");throw error}
    }
    func cached() throws -> [Entry] {
        let stmt = try Statement(db,"SELECT path,folder,modified,size,added FROM files")
        var result = [Entry]()
        while try stmt.step() {
            if result.count % 256 == 0 {try Task.checkCancellation()}
            var entry = Entry(path:stmt.text(0),folder:stmt.text(1)=="1",modified:Date(timeIntervalSince1970:sqlite3_column_double(stmt.ptr,2)),bytes:Int(stmt.text(3)))
            entry.added = Double(stmt.text(4)).map{Date(timeIntervalSince1970:$0)}
            result.append(entry)
        }
        return result
    }
    @discardableResult func sync(_ entries:[Entry], ocr:Bool, base:UUID?=nil, delta:ScanDelta?=nil, progress:(Int,Int)->Void) throws -> UUID {
        let token=UUID()
        let insert = try Statement(db,"INSERT INTO files(path,folder,modified,size,added) VALUES(?,?,?,?,?)")
        let drop = try Statement(db,"DELETE FROM files WHERE id=?")
        // A file occupies a block of rowids. Offset zero is for non-paged text.
        let wipe = try Statement(db,"DELETE FROM pages WHERE rowid BETWEEN ? AND ?")
        var work = [(Int64,Entry)]()
        try transaction {
            try Task.checkCancellation()
            var subset:ScanDelta?
            if let base,let delta,delta.previousCount>0,
               entries.count==delta.previousCount-delta.oldPaths.count+delta.entries.count {
                let check=try Statement(db,"SELECT 1 FROM snapshot WHERE id=1 AND complete=1 AND token=? AND ocr=? AND n=?")
                check.bind([base.uuidString,ocr ? "1":"0",String(delta.previousCount)])
                if try check.step() {subset=delta}
            }
            // Only a completed extraction may serve as the next incremental base.
            let begin=try Statement(db,"INSERT OR REPLACE INTO snapshot VALUES(1,?,0,?,?)")
            begin.bind([token.uuidString,ocr ? "1":"0",String(entries.count)])
            try begin.step()
            let select="SELECT id,path,folder,modified,size,added,ready FROM files"
            var stored = [String:(Int64,Bool,Double,Int?,Double?,Bool)]()
            func load(_ sql:String,_ paths:[String]) throws {
                let old=try Statement(db,sql)
                old.bind(paths)
                while try old.step() {
                    if stored.count%1024==0 {try Task.checkCancellation()}
                    stored[old.text(1)] = (sqlite3_column_int64(old.ptr,0),old.text(2)=="1",sqlite3_column_double(old.ptr,3),Int(old.text(4)),Double(old.text(5)),old.text(6)=="1")
                }
            }
            if let paths=subset?.oldPaths,paths.count<500 {
                if !paths.isEmpty {try load(select+" WHERE path IN ("+Array(repeating:"?",count:paths.count).joined(separator:",")+")",paths)}
                if stored.count != paths.count {subset=nil;stored.removeAll()}
            } else {subset=nil}
            if subset==nil {try load(select,[])}
            func remove(_ id:Int64) throws {
                wipe.bind([String(id*1024),String(id*1024+1023)])
                try wipe.step()
                drop.bind([String(id)])
                try drop.step()
            }
            for entry in subset?.entries ?? entries {
                try Task.checkCancellation()
                let meta = stored.removeValue(forKey:entry.path)
                let added = entry.added?.timeIntervalSince1970
                let modified = entry.modified.timeIntervalSince1970
                let id: Int64
                if let meta, meta.1 == (entry.kind == .folder), meta.2 == modified, meta.3 == entry.bytes,
                   (meta.4 ?? 0).isAlmost(added ?? 0) {
                    if meta.5 {continue}
                    id = meta.0
                } else {
                    if let meta { try remove(meta.0) }
                    insert.bind([entry.path,entry.kind == .folder ? "1":"0",String(modified),entry.bytes.map{String($0)} ?? "",added.map{String($0)} ?? ""])
                    try insert.step()
                    id = sqlite3_last_insert_rowid(db)
                }
                if Extraction.supported(entry,ocr:ocr) {work.append((id,entry))}
            }
            for value in stored.values {try Task.checkCancellation();try remove(value.0)}
        }
        let add = try Statement(db,"INSERT INTO pages(rowid,body) VALUES(?,?)")
        let mark = try Statement(db,"UPDATE files SET ready=1 WHERE id=? AND path=? AND modified=? AND ready=0 AND (SELECT token FROM snapshot WHERE id=1)=?")
        var batch=[(Int64,Entry,[Page])]()
        var bytes=0,started=ProcessInfo.processInfo.systemUptime,last=started
        let revision=token.uuidString
        func flush() throws {
            guard !batch.isEmpty else {return}
            try transaction {
                for (id,entry,pages) in batch {
                    try Task.checkCancellation()
                    mark.bind([String(id),entry.path,String(entry.modified.timeIntervalSince1970),revision])
                    try mark.step()
                    guard sqlite3_changes(db) == 1 else {throw CancellationError()}
                    for page in pages {
                        try Task.checkCancellation()
                        add.bind([String(id*1024+Int64(page.number)),page.body])
                        try add.step()
                    }
                }
            }
            batch.removeAll(keepingCapacity:true)
            bytes=0;started=ProcessInfo.processInfo.systemUptime
        }
        for (pos,job) in work.enumerated() {
            try Task.checkCancellation()
            let (id,entry)=job
            let now=ProcessInfo.processInfo.systemUptime
            let single=(entry.bytes ?? 0)>131072 || !["txt","md","markdown","csv","log","tsv","tex","srt"].contains(entry.ext)
            if single || now-started>=0.04 {try flush()}
            if pos==0 || now-last>0.6 {try flush();progress(pos,work.count);last=now}
            try Task.checkCancellation()
            let pages=autoreleasepool {Extraction.read(entry,ocr:ocr)}
            try Task.checkCancellation()
            batch.append((id,entry,pages))
            for page in pages {bytes+=page.body.utf8.count}
            if single || pos==0 || batch.count>=24 || bytes>=262144 {try flush()}
        }
        try flush()
        try Task.checkCancellation()
        let finish=try Statement(db,"UPDATE snapshot SET complete=1 WHERE id=1 AND token=?")
        finish.bind([token.uuidString])
        try finish.step()
        guard sqlite3_changes(db)==1 else {throw CancellationError()}
        progress(work.count,work.count)
        return token
    }

    private func alternatives(_ word:String) throws -> [String] {
        guard fuzzyEligible(word) else {return []}
        let prefix = String(word.prefix(2))
        let stmt = try Statement(db,"SELECT term FROM vocab WHERE term >= ? AND term < ? LIMIT 16000")
        stmt.bind([prefix,prefix+"\u{10ffff}"])
        // Bytes de la palabra preparados una vez para todo el recorrido del vocabulario.
        let prepared = Array(word.utf8)
        var result = [String]()
        while try stmt.step() {
            try Task.checkCancellation()
            // Count every row toward the original SQL LIMIT, including rejected terms.
            guard abs(Int(sqlite3_column_bytes(stmt.ptr,0))-prepared.count)<=1 else {continue}
            let term = stmt.text(0)
            if term != word && nearbyPrepared(prepared,term) {result.append(term)}
            if result.count == 14 {break}
        }
        // A different first or second letter can fall outside the prefix range.
        if result.isEmpty {
            let chars = Array(word)
            var pool = Set<String>()
            for i in 0...1 {
                var cut = chars
                cut.remove(at:i)
                pool.insert(String(cut))
                var swapped = chars
                swapped.swapAt(i,i+1)
                pool.insert(String(swapped))
                for ch in "abcdefghijklmnopqrstuvwxyz" {
                    var alt = chars
                    alt[i] = ch
                    pool.insert(String(alt))
                    alt = chars
                    alt.insert(ch,at:i)
                    pool.insert(String(alt))
                }
            }
            pool.remove(word)
            let lookup = try Statement(db,"SELECT term FROM vocab WHERE term IN ("+Array(repeating:"?",count:pool.count).joined(separator:",")+")")
            lookup.bind(Array(pool))
            while try lookup.step() {result.append(lookup.text(0))}
        }
        return result
    }
    func matches(_ query: Query) throws -> [Entry] {
        guard !query.exact,query.scope != .name,!query.keys.isEmpty,query.keys.count <= 30, query.compact.count >= 2 else {return []}
        var found = Set<String>(), result = [Entry]()
        func search(_ groups:[[String]]) throws {
            let expression = groups.map { options in
                "("+options.map{"\""+$0+"\"" + ($0.count >= 3 ? "*":"")}.joined(separator:" OR ")+")"
            }.joined(separator:" AND ")
            let stmt = try Statement(db,"""
            SELECT f.path,f.modified,f.size,f.added,pages.rowid%1024,
                   snippet(pages,0,'','','…',19)
            FROM pages JOIN files f ON f.id=pages.rowid/1024 WHERE pages MATCH ?
            ORDER BY rank LIMIT 2500
            """)
            stmt.bind([expression])
            let words = groups.flatMap{$0}
            while try stmt.step() {
                try Task.checkCancellation()
                let path = stmt.text(0)
                guard found.insert(path).inserted else {continue}
                var item = Entry(path:path,modified:Date(timeIntervalSince1970:sqlite3_column_double(stmt.ptr,1)),bytes:Int(stmt.text(2)))
                item.added = Double(stmt.text(3)).map{Date(timeIntervalSince1970:$0)}
                guard query.accepts(item) else {continue}
                let snippet = String(stmt.text(5).prefix(500)).split(whereSeparator:\.isWhitespace).joined(separator:" ")
                item.passage = Passage(snippet:snippet,page:Int(stmt.text(4)) ?? 0,matches:words)
                result.append(item)
            }
        }
        let direct = query.keys.map{[$0]}
        try search(direct)
        if result.count < 12 && query.keys.count <= 6 {
            let expanded = try query.keys.map{[$0] + (try alternatives($0))}
            if expanded != direct {try search(expanded)}
            if result.isEmpty && query.keys.count == 1 && (6...36).contains(query.compact.count) {
                let key = query.compact
                for cut in 3...(key.count-3) {
                    try search([[String(key.prefix(cut))],[String(key.dropFirst(cut))]])
                    if !result.isEmpty {break}
                }
            }
        }
        if result.count<12,query.keys.count>1,let first=query.keys.first, nearby(first,"apuntes") {
            let topic=Array(query.keys.dropFirst())
            try search(topic.map{[$0]})
            if result.isEmpty {try search(try topic.map{[$0] + (try alternatives($0))})}
        }
        if result.isEmpty && query.keys.count>1 && query.compact.count>=4 {try search([[query.compact]])}
        return result
    }
}

private extension Double {
    func isAlmost(_ x:Double)->Bool {abs(self-x)<0.00001}
}
