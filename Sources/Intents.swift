import AppIntents
import AppKit

enum SearchLink {
    static func query(_ url:URL) -> String? {
        guard url.scheme=="lupa-guim", url.host=="buscar",
              let value=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{$0.name=="q"})?.value,
              !value.isEmpty,value.count<=500 else {return nil}
        return value
    }
}

// System discovery requires the Xcode metadata processing phase.
// External requests only open a search. They never dispatch a file operation.
struct SearchLupaIntent: AppIntent {
    static let title:LocalizedStringResource="Buscar en Lupa"
    static let description=IntentDescription("Busca por nombre y dentro de los documentos de la carpeta activa.")
    static let openAppWhenRun=true
    @Parameter(title:"¿Qué quieres buscar?") var query:String
    @MainActor func perform() async throws -> some IntentResult {
        guard let app=NSApp.delegate as? App else {throw LupaError("Abre Lupa antes de buscar.")}
        app.startSearch(String(query.prefix(500)))
        return .result()
    }
}

struct LupaShortcuts:AppShortcutsProvider {
    static var appShortcuts:[AppShortcut] {
        AppShortcut(intent:SearchLupaIntent(),phrases:["Buscar en \(.applicationName)","Busca con \(.applicationName)"],shortTitle:"Buscar en Lupa",systemImageName:"magnifyingglass")
    }
}
