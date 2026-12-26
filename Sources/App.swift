import AppKit
import SwiftUI
import Carbon.HIToolbox
import Quartz
import PDFKit

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model: Model
    private(set) var window: NSWindow!
    var quick:QuickPanel?
    var state:QuickState?
    private var queuedQuery:String?
    private var panel: NSPanel?
    private(set) var infoPanel: NSPanel?
    private var infoState: InfoState?
    private var hotKeyRef: EventHotKeyRef?
    private var keyMonitor: Any?
    var checkingPermissions = false

    init(model: Model = Model()) { self.model = model }

    func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenu()
        makeWindow()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event) == true ? nil : event
        }
        model.toggleHotKey = { [weak self] in self?.setShortcut() }
        model.toggleHUD = { [weak self] in self?.toggleQuick() }
        model.runCommand = { [weak self] command in self?.execute(command) }
        Timer.scheduledTimer(withTimeInterval:3600,repeats:true) { [weak self] _ in self?.model.automaticReview() }
        Timer.scheduledTimer(withTimeInterval:30,repeats:true) { [weak self] _ in self?.model.refreshStudyInbox() }
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, info in
            guard let info else { return OSStatus(eventNotHandledErr) }
            let app = Unmanaged<App>.fromOpaque(info).takeUnretainedValue()
            app.toggleQuick()
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), nil)
        if UserDefaults.standard.object(forKey:"quickEnabled") as? Bool ?? true { setShortcut() }
        let center=NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification,NSWorkspace.didUnmountNotification,NSWorkspace.didRenameVolumeNotification] {
            center.addObserver(self,selector:#selector(refreshLocations),name:name,object:nil)
        }
        model.restore()
        model.automaticReview()
        model.refreshDesktop()
        Timer.scheduledTimer(withTimeInterval:3600,repeats:true) { [weak self] _ in self?.model.refreshDesktop() }
        model.refreshStudyInbox()
        show()
        if let queuedQuery {startSearch(queuedQuery)}
        if CommandLine.arguments.contains("--solicitar-permisos") { requestPermissions() }
    }

    func application(_ application:NSApplication, open urls:[URL]) {
        guard let url=urls.first,let q=SearchLink.query(url) else {return}
        if window==nil {queuedQuery=q} else {startSearch(q)}
    }

    func makeWindow() {
        model.preview = { [weak self] item in self?.preview(item) }
        model.information = { [weak self] item in self?.showInfo(item) }
        let w = ExplorerWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 684),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.model=model
        w.registerForDraggedTypes([.fileURL])
        w.title = "Lupa"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.isMovableByWindowBackground = true
        w.minSize = NSSize(width: 920, height: 520)
        let host=NSHostingView(rootView: MainView(model: model))
        host.sizingOptions = [.minSize]
        w.contentView = host
        w.setContentSize(NSSize(width:1080,height:684))
        w.center()
        w.delegate = self
        window = w
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
        model.focusToken += 1
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.transferring else { return .terminateNow }
        model.notify("Espera a que termine el traslado antes de salir")
        return .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !model.hotKey && !model.autoOrganize }

    @objc private func refreshLocations() {model.updateLocations()}
    func applicationDidBecomeActive(_ notification: Notification) {model.updateLocations();model.activated()}

    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === infoPanel {
            infoState?.task?.cancel()
            infoState = nil
            infoPanel = nil
        } else if notification.object as? NSWindow === window {
            panel?.close()
            infoPanel?.close()
        }
    }

    private func showInfo(_ entry: Entry) {
        let state = InfoState()
        let info = infoPanel ?? NSPanel(contentRect: NSRect(x:0,y:0,width:450,height:630),
            styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        info.isReleasedWhenClosed = false
        info.hidesOnDeactivate = false
        info.title = "Información de " + entry.name
        info.delegate = self
        infoState?.task?.cancel()
        infoState = state
        let host = NSHostingView(rootView: FileInfoView(entry:entry,state:state))
        host.sizingOptions = [.minSize]
        info.contentView = host
        #if UI_TEST
        info.setFrameOrigin(NSPoint(x:-20000,y:-20000))
        #else
        if infoPanel == nil { info.center() }
        #endif
        infoPanel = info
        info.makeKeyAndOrderFront(nil)
        state.load(entry)
    }

    private func setShortcut() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
            model.hotKey = false
        } else {
            let code = EventHotKeyID(signature: 0x4C555041, id: 1)
            let result = RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey), code,
                                             GetApplicationEventTarget(), 0, &hotKeyRef)
            model.hotKey = result == noErr
            if !model.hotKey {
                let alert = NSAlert()
                alert.messageText = "No se pudo activar ⌥Espacio"
                alert.informativeText = "Es posible que otra aplicación ya esté usando este atajo."
                alert.runModal()
            }
        }
        UserDefaults.standard.set(model.hotKey, forKey: "quickEnabled")
    }

    private func preview(_ entry: Entry) {
        let url = entry.url
        let bounds = NSRect(x: 0, y: 0, width: 680, height: 510)
        let preview = NSPanel(contentRect: bounds, styleMask: [.titled, .resizable, .closable],
                              backing: .buffered, defer: false)
        if let passage=entry.passage, passage.page>0,let doc=PDFDocument(url:url),let page=doc.page(at:passage.page-1) {
            let pdf=PDFView(frame:bounds)
            pdf.document=doc
            pdf.autoScales=true
            pdf.displayMode = .singlePageContinuous
            preview.contentView=pdf
            preview.title=entry.name+" · Página "+String(passage.page)
            pdf.go(to:page)
            if let body=page.string,let found=passage.matches.compactMap({body.range(of:$0,options:[.diacriticInsensitive,.caseInsensitive])}).first,
               let selection=page.selection(for:NSRange(found,in:body)) {
                pdf.setCurrentSelection(selection,animate:false)
                pdf.go(to:selection)
            }
        } else {
        guard let view = QLPreviewView(frame: bounds, style: .normal) else { return }
        preview.title = url.lastPathComponent
        preview.contentView = view
        view.previewItem = url as NSURL
        }
        preview.isReleasedWhenClosed = false
        preview.center()
        panel?.close()
        panel = preview
        preview.makeKeyAndOrderFront(nil)
    }

    func handle(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let code = Int(event.keyCode)
        if quick?.isKeyWindow==true,let state {
            if (quick?.firstResponder as? NSTextView)?.hasMarkedText()==true {return false}
            switch code {
            case kVK_Escape:closeQuick()
            case kVK_DownArrow:state.index=min(state.index+1,max(0,state.count-1))
            case kVK_UpArrow:state.index=max(0,state.index-1)
            case kVK_Return,kVK_ANSI_KeypadEnter:
                if mods == .command {let value=state.text;closeQuick();startSearch(value)}
                else {state.enter()}
            default:return false
            }
            return true
        }
        if let infoPanel, infoPanel.isKeyWindow {
            if (mods.isEmpty && code == kVK_Escape) || (mods == .command && code == kVK_ANSI_W) {
                infoPanel.close()
                return true
            }
            return false
        }
        if let panel, panel.isKeyWindow {
            if (mods.isEmpty && [kVK_Escape, kVK_Space].contains(code)) ||
                (mods == .command && code == kVK_ANSI_Y) {
                panel.close()
                return true
            }
            return false
        }
        guard window.isKeyWindow, NSApp.modalWindow == nil, model.root != nil else { return false }
        guard window.attachedSheet == nil, model.sheet == nil else { return false }
        if let editor = window.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        if model.section != .files {
            if code==kVK_Escape {model.runReview(.files);return true}
            return false
        }
        let editing = (window.firstResponder as? NSTextView)?.isFieldEditor == true
        let model = editing ? self.model : self.model.activePane
        if let root=model.root {
            if mods == .command {
                switch code {
                case kVK_ANSI_I: fileInformation();return true
                case kVK_ANSI_T:self.model.newTab(root);return true
                case kVK_ANSI_W where self.model.tabs.count>1:self.model.closeTab(self.model.currentTab);return true
                case kVK_ANSI_LeftBracket:model.goBack();return true
                case kVK_ANSI_RightBracket:model.goForward();return true
                case kVK_UpArrow:model.up();return true
                case kVK_ANSI_1:model.showGrid=true;return true
                case kVK_ANSI_2:model.showGrid=false;return true
                case kVK_ANSI_C where !editing:model.copyFiles();return true
                case kVK_ANSI_V where !editing:model.paste();return true
                case kVK_Delete where !editing:model.trash(model.selection);return true
                case kVK_ANSI_A where !editing || model.text.isEmpty:
                    model.selectAllResults()
                    return true
                case kVK_ANSI_Z where !editing || model.text.isEmpty:
                    if let op=self.model.operations.first {self.model.undo(op)}
                    return true
                default:break
                }
            }
            if mods == [.command,.shift] && code==kVK_ANSI_N {model.nameDialog();return true}
            if mods == [.command,.option] && code==kVK_ANSI_V {model.paste(move:true);return true}
        }
        if mods == .command && [kVK_Return, kVK_ANSI_KeypadEnter].contains(code) { model.act(.reveal); return true }
        guard mods.isEmpty else { return false }
        if model.showGrid && [kVK_LeftArrow,kVK_RightArrow,kVK_UpArrow,kVK_DownArrow].contains(code) && (!editing || [kVK_UpArrow,kVK_DownArrow].contains(code)) {
            let current=model.grid?.selectionIndexes.first ?? 0
            let count=model.grid?.columnCount ?? 1
            let delta = code==kVK_LeftArrow ? -1 : code==kVK_RightArrow ? 1 : code==kVK_UpArrow ? -count:count
            let next=max(0,min(model.matches.count-1,current+delta))
            if model.matches.indices.contains(next) {model.grid?.select([next]);model.grid?.scrollToItems(at:[IndexPath(item:next,section:0)],scrollPosition:.nearestVerticalEdge)}
            return true
        }
        switch code {
        case kVK_UpArrow: model.table?.move(-1)
        case kVK_DownArrow: model.table?.move(1)
        case kVK_Return, kVK_ANSI_KeypadEnter: model.act(.open)
        case kVK_Escape:
            if model.text.isEmpty { model.resetFilters() }
            else { model.text = ""; model.focusToken += 1 }
        case kVK_Space where !editing: model.act(.preview)
        default:
            if model.owner == nil, !editing, window.firstResponder === model.table || window.firstResponder === model.grid, let chars = event.characters, let char = chars.first, char.isLetter || char.isNumber {
                model.text = chars
                model.resumeTyping += 1
                return true
            }
            return false
        }
        return true
    }

    private func makeMenu() {
        let bar = NSMenu()
        func menu(_ name: String) -> NSMenu {
            let sub = NSMenu(title: name)
            let parent = NSMenuItem()
            parent.submenu = sub
            bar.addItem(parent)
            return sub
        }
        func add(_ menu: NSMenu, _ title: String, _ key: String, _ action: Selector,
                 _ modifiers: NSEvent.ModifierFlags = .command) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            if responds(to: action) { item.target = self }
        }
        let app = menu("Lupa")
        add(app, "Acerca de Lupa", "", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
        add(app, "Personalizar Lupa…", ",", #selector(options))
        addPermissions(to: app)
        app.addItem(.separator())
        add(app, "Ocultar Lupa", "h", #selector(NSApplication.hide(_:)))
        add(app, "Salir de Lupa", "q", #selector(NSApplication.terminate(_:)))
        let files = menu("Archivo")
        add(files, "Lupa rápida", "k", #selector(openQuick))
        add(files, "Nueva carpeta…", "n", #selector(createFolder), [.command,.shift])
        add(files, "Mover a una carpeta…", "m", #selector(chooseTarget), [.command,.shift])
        add(files, "Nueva carpeta con la selección…", "g", #selector(groupFiles), [.command,.option])
        add(files, "Renombrar en lote…", "r", #selector(batchNames), [.command,.shift])
        add(files, "Organización inteligente…", "", #selector(smart))
        add(files, "Elegir carpeta…", "o", #selector(folder))
        add(files, "Actualizar", "r", #selector(refresh))
        add(files, "Alternar archivos ocultos", ".", #selector(hidden), [.command, .shift])
        files.addItem(.separator())
        add(files, "Obtener información", "i", #selector(fileInformation))
        add(files, "Vista rápida", "y", #selector(quickLook))
        add(files, "Copiar ruta", "c", #selector(copyPath), [.command, .shift])
        add(files, "Cerrar", "w", #selector(NSWindow.performClose(_:)))
        let edit = menu("Edición")
        add(edit, "Deshacer", "z", Selector(("undo:")))
        add(edit, "Rehacer", "z", Selector(("redo:")), [.command, .shift])
        edit.addItem(.separator())
        add(edit, "Cortar", "x", #selector(NSText.cut(_:)))
        add(edit, "Copiar", "c", #selector(NSText.copy(_:)))
        add(edit, "Pegar", "v", #selector(NSText.paste(_:)))
        add(edit, "Seleccionar todo", "a", #selector(NSText.selectAll(_:)))
        add(edit, "Buscar", "f", #selector(focus))
        let windows = menu("Ventana")
        add(windows, "Dividir ventana", "\\", #selector(splitWindow))
        add(windows, "Vista previa lateral", "p", #selector(inspect), [.command,.shift])
        add(windows, "Minimizar", "m", #selector(NSWindow.performMiniaturize(_:)))
        add(windows, "Mostrar Lupa", "1", #selector(focus))
        NSApp.windowsMenu = windows
        NSApp.mainMenu = bar
    }

    @objc private func openQuick() {toggleQuick()}
    @objc private func splitWindow() { if model.sheet == nil,model.root != nil {model.toggleSplit()} }
    @objc private func inspect() { model.style.preview.toggle() }
    @objc private func options() { model.present(.settings) }
    @objc private func smart() { model.present(.smart) }
    @objc private func batchNames() { model.activePane.presentSelection(.rename) }
    @objc private func chooseTarget() { model.activePane.presentSelection(.move) }
    @objc private func groupFiles() { model.activePane.presentSelection(.group) }
    @objc private func createFolder() {model.activePane.nameDialog()}
    @objc private func folder() { model.pick() }
    @objc private func refresh() { model.activePane.scan() }
    @objc private func hidden() { model.showHidden() }
    @objc private func fileInformation() {
        guard model.section == .files, !model.searching, let entry = model.activePane.selection.first else {return}
        showInfo(entry)
    }
    @objc private func quickLook() { model.activePane.act(.preview) }
    @objc private func copyPath() { model.activePane.act(.copyPath) }
    @objc private func focus() { model.runReview(.files);show() }
}

#if !UI_TEST
@main
struct Lupa {
    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
