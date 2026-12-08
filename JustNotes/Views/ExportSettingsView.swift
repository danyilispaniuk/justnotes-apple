import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Turns auto export on (by picking a folder) or off, and shows how the last export went.
struct ExportSettingsView: View {
    @Environment(AutoExport.self) private var autoExport
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var isPickingFolder = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let folderName = autoExport.folderName {
                        LabeledContent("Folder", value: "\(folderName)/\(MarkdownExport.folderName)")
                        if let lastExport = autoExport.lastExport {
                            LabeledContent("Last export") {
                                Text("\(autoExport.lastExportCount) notes, \(lastExport.formatted(date: .omitted, time: .shortened))")
                            }
                        }
                    } else {
                        LabeledContent("Auto export", value: "Off")
                    }
                    if let error = autoExport.lastError {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                } footer: {
                    Text("Each note is saved as a Markdown (.md) file in a JustNotes folder inside the folder you choose, such as one in iCloud Drive. A drawing is saved as a picture (.png) next to its note. The files are updated whenever you add, edit or delete a note. Turning auto export off keeps the files.")
                }

                Section {
                    Button(autoExport.isOn ? "Choose Another Folder…" : "Choose Folder…") {
                        isPickingFolder = true
                    }
                    if autoExport.isOn {
                        Button("Export Now") {
                            autoExport.export(from: modelContext)
                        }
                        Button("Turn Off Auto Export", role: .destructive) {
                            autoExport.stop()
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Export")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileImporter(isPresented: $isPickingFolder, allowedContentTypes: [.folder]) { result in
                switch result {
                case .success(let url):
                    autoExport.chooseFolder(url, context: modelContext)
                case .failure(let error):
                    autoExport.report(error)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 320)
        #endif
    }
}

#Preview {
    ExportSettingsView()
        .environment(AutoExport(defaults: UserDefaults(suiteName: "preview") ?? .standard))
        .modelContainer(previewContainer)
}
