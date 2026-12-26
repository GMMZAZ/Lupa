import Foundation

struct RowRefresh {
    let revision:Int
    let changed:IndexSet

    // Only metadata changes at stable positions. Structural changes use the
    // existing AppKit reload path, with its original selection and scroll rules.
    static func prepare(_ old:[Entry],_ new:[Entry],revision:Int) throws -> RowRefresh? {
        guard old.count==new.count,!old.isEmpty else {return nil}
        var changed=IndexSet()
        for i in old.indices {
            if i%2048==0 {try Task.checkCancellation()}
            guard old[i].path==new[i].path else {return nil}
            if !same(old[i],new[i]) {
                changed.insert(i)
                if changed.count>32 {return nil}
            }
        }
        return RowRefresh(revision:revision,changed:changed)
    }

    static func same(_ a:Entry,_ b:Entry)->Bool {
        a.path==b.path && a.modified==b.modified && a.bytes==b.bytes && a.kind==b.kind && a.passage==b.passage && a.added==b.added
    }

    static func paths(_ indexes:IndexSet,in rows:[Entry])->Set<String> {
        var paths=Set<String>(minimumCapacity:indexes.count)
        for i in indexes where rows.indices.contains(i) {paths.insert(rows[i].path)}
        return paths
    }

    static func recover(_ paths:Set<String>,in rows:[Entry]) -> IndexSet {
        guard !paths.isEmpty else {return []}
        var indexes=IndexSet()
        for i in rows.indices where paths.contains(rows[i].path) {indexes.insert(i)}
        return indexes
    }
}