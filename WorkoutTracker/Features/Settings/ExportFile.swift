import SwiftUI
import UniformTypeIdentifiers

/// Finished file bytes for the system save panel (`fileExporter`).
/// Only written, never opened: importing reads the picked file's data directly.
nonisolated struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText]

    let data: Data
    let contentType: UTType
    /// Suggested file name, without the extension.
    let name: String
    let kind: BackupStore.ExportKind

    init(data: Data, contentType: UTType, name: String, kind: BackupStore.ExportKind) {
        self.data = data
        self.contentType = contentType
        self.name = name
        self.kind = kind
    }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.fileReadUnsupportedScheme)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
