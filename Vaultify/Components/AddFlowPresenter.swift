import SwiftUI

/// Presents the flow chosen in the "+" menu (or a folder's "Import here").
struct AddFlowPresenter: ViewModifier {
    @Binding var flow: AddFlow?
    let folder: Folder?
    @Environment(\.services) private var services

    func body(content: Content) -> some View {
        content.sheet(item: $flow) { flow in
            sheet(for: flow)
        }
    }

    @ViewBuilder
    private func sheet(for flow: AddFlow) -> some View {
        switch flow {
        case .importPhotos, .importVideos:
            PhotoPickerView(filter: flow == .importPhotos ? .images : .videos) { results in
                self.flow = nil
                let target = folder
                Task { await services?.importer.importPickerResults(results, into: target) }
            }
            .ignoresSafeArea()
        case .importFiles:
            DocumentImportPicker { urls in
                self.flow = nil
                let target = folder
                Task { await services?.importer.importFiles(urls, into: target, deleteSourceAfter: true) }
            }
            .ignoresSafeArea()
        case .newFolder:
            FolderEditorSheet(mode: .create(parent: folder))
        case .newCategory:
            CategoryEditorSheet(category: nil)
        case .importLibrary:
            PhotoLibraryImportView(source: .library, folder: folder)
        case .importHidden:
            PhotoLibraryImportView(source: .hidden, folder: folder)
        case .restoreBackup:
            BackupFilePicker { urls in
                self.flow = nil
                if !urls.isEmpty { services?.backups.pendingRestoreURLs = urls }
            }
            .ignoresSafeArea()
        }
    }
}

extension View {
    func addFlowPresenter(flow: Binding<AddFlow?>, folder: Folder?) -> some View {
        modifier(AddFlowPresenter(flow: flow, folder: folder))
    }
}
