import SwiftUI

struct RepeatedApp: Identifiable {
    struct Installation: Identifiable {
        let entry: Entry
        let version: String
        var id: String { entry.path }
        var system: Bool { id.hasPrefix("/System/") }
    }
    let id: String
    let installs: [Installation]

    static func find(in entries: [Entry]) throws -> [RepeatedApp] {
        var groups = [String: [Installation]]()
        var seen = Set<String>()
        for item in entries where item.kind != .folder && item.ext == "app" {
            try Task.checkCancellation()
            let url = URL(fileURLWithPath: item.path, isDirectory: true)
            guard let attrs = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  attrs.isDirectory == true, attrs.isSymbolicLink != true,
                  seen.insert(url.resolvingSymlinksInPath().path).inserted,
                  let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let key = info["CFBundleIdentifier"] as? String, !key.isEmpty else { continue }
            let version = info["CFBundleShortVersionString"] as? String ?? "—"
            let build = (info["CFBundleVersion"] as? String).map { " (\($0))" } ?? ""
            groups[key.lowercased(), default: []].append(Installation(entry: item, version: version + build))
        }
        return groups.compactMap { key, items -> RepeatedApp? in
            guard items.count > 1 else { return nil }
            let ordered = items.sorted { a,b in
                if a.system != b.system { return a.system }
                return a.entry.path.localizedStandardCompare(b.entry.path) == .orderedAscending
            }
            return RepeatedApp(id: key, installs: ordered)
        }.sorted { $0.installs[0].entry.key < $1.installs[0].entry.key }
    }
}

struct ApplicationCopies: View {
    let group: RepeatedApp
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                ResultIcon(entry: group.installs[0].entry, hidden: false).frame(width: 32, height: 32)
                Text(group.installs[0].entry.url.deletingPathExtension().lastPathComponent).font(.headline)
                Spacer()
                Text("\(group.installs.count) ubicaciones").foregroundStyle(.secondary)
            }
            ForEach(group.installs) { copy in
                HStack {
                    if copy.system { Label("Sistema", systemImage: "lock.fill").foregroundStyle(Color.lupa) }
                    Text(copy.id).lineLimit(1).truncationMode(.middle).help(copy.id)
                    Spacer()
                    Text(copy.version).foregroundStyle(.secondary).lineLimit(1).help(copy.version)
                    Button { NSWorkspace.shared.activateFileViewerSelecting([copy.entry.url]) }
                        label: { Image(systemName: "folder") }.help("Mostrar en Finder")
                }.font(.callout)
            }
        }.padding(.vertical, 6)
    }
}
