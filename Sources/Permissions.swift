import AppKit
import ApplicationServices

extension App {
    func addPermissions(to menu: NSMenu) {
        let group = NSMenuItem(title: "Permisos de Lupa", action: nil, keyEquivalent: "")
        let sub = NSMenu(title: group.title)
        group.submenu = sub
        menu.addItem(group)
        sub.addItem(withTitle: "Solicitar permisos…", action: #selector(requestPermissions), keyEquivalent: "").target = self
        sub.addItem(.separator())
        for (name, pane) in [("Acceso completo al disco", "AllFiles"), ("Archivos y carpetas", "FilesAndFolders"),
                             ("Accesibilidad", "Accessibility"), ("Automatización", "Automation")] {
            let item = sub.addItem(withTitle: name + "…", action: #selector(openPrivacy(_:)), keyEquivalent: "")
            item.representedObject = pane
            item.target = self
        }
    }

    @objc private func openPrivacy(_ sender: NSMenuItem) {
        guard let pane = sender.representedObject as? String else { return }
        if pane == "AllFiles" || pane == "Accessibility" {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func requestPermissions() {
        guard !checkingPermissions else { return }
        checkingPermissions = true
        DispatchQueue.global(qos: .userInitiated).async {
            let finder = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
            let status = AEDeterminePermissionToAutomateTarget(finder.aeDesc, typeWildCard, typeWildCard, true)
            let fm = FileManager.default
            var lines = ["Automatización de Finder · " + (status == noErr ? "permitida" : "revisar en Ajustes")]
            for (name, location) in [("Escritorio", FileManager.SearchPathDirectory.desktopDirectory),
                                      ("Documentos", .documentDirectory), ("Descargas", .downloadsDirectory),
                                      ("Imágenes", .picturesDirectory)] {
                guard let url = fm.urls(for: location, in: .userDomainMask).first else { continue }
                var failed = false
                let children = fm.enumerator(at: url, includingPropertiesForKeys: [], options: [.skipsSubdirectoryDescendants],
                    errorHandler: { _, _ in failed = true; return false })
                _ = children?.nextObject()
                lines.append(name + (children != nil && !failed ? " · lectura disponible" : " · revisar acceso"))
            }
            DispatchQueue.main.async { [lines] in
                self.checkingPermissions = false
                let trusted = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                let alert = NSAlert()
                alert.messageText = "Permisos de Lupa"
                alert.informativeText = (lines + ["Accesibilidad · " + (trusted ? "permitida" : "pendiente de autorización")]).joined(separator: "\n") +
                    "\n\nEl acceso completo al disco permite leer datos privados, incluso correo y mensajes. Para revisarlo, añade o activa la copia de Lupa que se mostrará en Finder. macOS puede pedirte que reinicies Lupa."
                alert.addButton(withTitle: "Revisar acceso al disco")
                alert.addButton(withTitle: "Cerrar")
                alert.beginSheetModal(for: self.window) { response in
                    if response == .alertFirstButtonReturn {
                        let item = NSMenuItem()
                        item.representedObject = "AllFiles"
                        self.openPrivacy(item)
                    }
                }
            }
        }
    }
}
