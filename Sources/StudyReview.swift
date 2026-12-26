import SwiftUI

struct StudyReview: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Button { model.runReview(.files) } label: { Image(systemName:"chevron.left") }
                    .help("Volver a Descargas")
                Text("Clasificar por tema").font(.title2.bold())
                Spacer()
                Button("Mis temas…"){model.present(.topics)}
                Button { model.refreshStudyInbox(force:true) } label: { Image(systemName:"arrow.clockwise") }
                    .help("Buscar propuestas nuevas")
                let count = model.studyPlans.filter { $0.selected && $0.ready }.count
                Button("Mover \(count) seleccionados") { model.applyStudyPlans() }
                    .buttonStyle(.borderedProminent)
                    .disabled(count == 0 || model.transferring)
            }
            Text("Revisa el nombre y la carpeta de cada propuesta. Puedes desmarcar los archivos que quieras dejar en Descargas.")
                .foregroundStyle(.secondary)
            if let message = model.studyMessage {
                Label(message,systemImage:"exclamationmark.triangle").foregroundStyle(.secondary)
            }
            Divider()
            if !model.studyLoaded && model.studyMessage == nil {
                ProgressView("Leyendo Descargas…")
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if model.studyPlans.isEmpty {
                ContentUnavailableView("Sin propuestas",systemImage:"doc.text.magnifyingglass",
                    description:Text("Lupa consulta los documentos recientes de Descargas. Las propuestas aparecen aquí al terminar."))
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:10) {
                        ForEach($model.studyPlans) { $plan in
                            StudyRow(plan:$plan,preview:{model.act(.preview,on:plan.entry)})
                            Divider()
                        }
                    }
                }.disabled(model.transferring)
            }
            if model.studyUncertain > 0 {
                Text(model.studyUncertain == 1 ? "1 documento sin tema claro permanece en Descargas." :
                     "\(model.studyUncertain) documentos sin tema claro permanecen en Descargas.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }.padding(22).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}

private struct StudyRow: View {
    @Binding var plan: StudyPlan
    let preview: () -> Void

    var body: some View {
        HStack(alignment:.top,spacing:12) {
            Toggle("Seleccionar \(plan.entry.name)",isOn:$plan.selected).labelsHidden()
                .accessibilityLabel("Seleccionar " + plan.entry.name)
                .padding(.top,3)
            ResultIcon(entry:plan.entry,hidden:false).frame(width:30,height:30)
            VStack(alignment:.leading,spacing:7) {
                HStack {
                    Text(plan.entry.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle).help(plan.entry.name)
                    Spacer()
                    Text(plan.customName ?? plan.subject?.rawValue ?? "Documento").font(.callout).foregroundStyle(.secondary)
                    Button(action:preview) { Image(systemName:"eye") }.help("Vista rápida")
                }
                HStack(spacing:4) {
                    TextField("Nombre",text:Binding(get:{plan.name},set:{plan.editedName=$0}))
                        .accessibilityLabel("Nombre de destino")
                    if !plan.entry.ext.isEmpty {
                        Text("." + (plan.entry.name as NSString).pathExtension).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    if let folder = plan.folder {
                        let path = (folder.path as NSString).abbreviatingWithTildeInPath
                        Text(verbatim:plan.createsFolder && plan.editedFolder == nil ? path + " (nueva carpeta)" : path)
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(folder.path)
                    } else {
                        Text("Elige la carpeta de destino").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Cambiar carpeta…",action:chooseFolder)
                }.font(.callout)
            }
        }.padding(.vertical,4)
    }

    private func chooseFolder() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        picker.directoryURL = plan.folder ?? Place.shortcuts[1].url
        picker.prompt = "Elegir destino"
        if picker.runModal() == .OK, let url = picker.url {
            plan.editedFolder = url.resolvingSymlinksInPath().standardizedFileURL
        }
    }
}
