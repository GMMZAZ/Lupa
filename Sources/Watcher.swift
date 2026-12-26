import Foundation
import CoreServices

// Deliver changes on the main queue. A stream owns its callback until invalidation.
final class Watcher {
    private var stream: FSEventStreamRef?
    private let change: (Set<String>?) -> Void
    private let root: String
    private let includeHidden: Bool

    init?(_ url: URL, hidden: Bool, change: @escaping (Set<String>?) -> Void) {
        self.change = change
        root = url.path
        includeHidden = hidden
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot
        guard let stream = FSEventStreamCreate(nil, { _, info, count, raw, flags, _ in
            guard let info else { return }
            let owner = Unmanaged<Watcher>.fromOpaque(info).takeUnretainedValue()
            let paths = raw.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            var changed=Set<String>()
            let ignore=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library").path+"/"
            let index=LocalIndex.directory.path+"/"
            for i in 0..<count {
                let path = String(cString: paths[i])
                let relative = path.hasPrefix(owner.root) ? path.dropFirst(owner.root.count) : path[...]
                let flag=FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged)
                if flags[i] & flag != 0 {owner.change(nil);return}
                if path.hasPrefix(index) || (path.hasPrefix(ignore) && !owner.root.hasPrefix(ignore)) {continue}
                if !owner.includeHidden && relative.contains("/.") {continue}
                if relative.contains("/node_modules/") || relative.contains("/DerivedData/") {continue}
                if flags[i] & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsDir) != 0 || !path.hasPrefix(owner.root+"/") {
                    owner.change(nil);return
                }
                changed.insert(path)
            }
            if !changed.isEmpty {owner.change(changed)}
        }, &context, [root] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.6,
            FSEventStreamCreateFlags(flags)) else { return nil }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, .main)
        if !FSEventStreamStart(stream) { return nil }
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
