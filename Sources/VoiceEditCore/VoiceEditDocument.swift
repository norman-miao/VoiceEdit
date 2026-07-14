import Foundation
import SwiftUI
import UniformTypeIdentifiers

public extension UTType {
    static let voiceEditProject = UTType(
        exportedAs: "com.voiceedit.project",
        conformingTo: .package
    )
}

public enum VoiceEditDocumentError: LocalizedError {
    case invalidPackage
    case missingManifest
    case missingAsset(String)
    case unsupportedSchema(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidPackage: return "这不是有效的 VoiceEdit 项目。"
        case .missingManifest: return "项目缺少 manifest.json。"
        case .missingAsset(let path): return "项目缺少图片资源：\(path)"
        case .unsupportedSchema(let version): return "不支持项目格式版本 \(version)。"
        }
    }
}

public struct VoiceEditDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.voiceEditProject] }
    public static var writableContentTypes: [UTType] { [.voiceEditProject] }

    public var manifest: ProjectManifest
    public var assets: [String: Data]

    public init() {
        self.manifest = ProjectManifest()
        self.assets = [:]
    }

    public init(configuration: ReadConfiguration) throws {
        try self.init(fileWrapper: configuration.file)
    }

    /// Loads a VoiceEdit package without depending on SwiftUI's private
    /// `ReadConfiguration` initializer. This is also used by automated checks.
    public init(fileWrapper: FileWrapper) throws {
        guard fileWrapper.isDirectory,
              let children = fileWrapper.fileWrappers else {
            throw VoiceEditDocumentError.invalidPackage
        }

        guard let manifestData = children["manifest.json"]?.regularFileContents else {
            throw VoiceEditDocumentError.missingManifest
        }

        let decoder = JSONDecoder.voiceEdit
        let decoded = try decoder.decode(ProjectManifest.self, from: manifestData)
        guard decoded.schemaVersion == 1 else {
            throw VoiceEditDocumentError.unsupportedSchema(decoded.schemaVersion)
        }

        self.manifest = decoded
        self.assets = [:]

        func collectFiles(in wrapper: FileWrapper, prefix: String) {
            guard let wrappers = wrapper.fileWrappers else { return }
            for (name, child) in wrappers {
                let path = prefix.isEmpty ? name : "\(prefix)/\(name)"
                if child.isDirectory {
                    collectFiles(in: child, prefix: path)
                } else if let data = child.regularFileContents {
                    assets[path] = data
                }
            }
        }

        for folder in ["assets", "versions", "masks"] {
            if let wrapper = children[folder] {
                collectFiles(in: wrapper, prefix: folder)
            }
        }

        for version in manifest.versions where assets[version.assetPath] == nil {
            throw VoiceEditDocumentError.missingAsset(version.assetPath)
        }
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try packageFileWrapper()
    }

    /// Produces the on-disk `.voiceedit` package and is shared by SwiftUI and
    /// the package round-trip checks.
    public func packageFileWrapper() throws -> FileWrapper {
        let encoder = JSONEncoder.voiceEdit
        let manifestData = try encoder.encode(manifest)
        var root: [String: FileWrapper] = [
            "manifest.json": FileWrapper(regularFileWithContents: manifestData)
        ]

        var folders: [String: [String: FileWrapper]] = [
            "assets": [:],
            "versions": [:],
            "masks": [:]
        ]

        for (path, data) in assets {
            let parts = path.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            folders[parts[0], default: [:]][parts[1]] = FileWrapper(regularFileWithContents: data)
        }

        for (folder, files) in folders where !files.isEmpty {
            root[folder] = FileWrapper(directoryWithFileWrappers: files)
        }
        return FileWrapper(directoryWithFileWrappers: root)
    }

    public var hasImage: Bool { !manifest.versions.isEmpty }

    public var currentVersion: VersionRecord? {
        guard let id = manifest.currentVersionID else { return manifest.versions.last }
        return manifest.versions.first(where: { $0.id == id })
    }

    public var originalVersion: VersionRecord? {
        manifest.versions.first(where: \.isOriginal)
    }

    public func imageData(for version: VersionRecord?) -> Data? {
        guard let version else { return nil }
        return assets[version.assetPath]
    }

    public var currentImageData: Data? { imageData(for: currentVersion) }
    public var originalImageData: Data? { imageData(for: originalVersion) }

    public mutating func importImage(data: Data, filename: String, fileExtension: String) {
        let safeExtension = fileExtension.isEmpty ? "jpg" : fileExtension.lowercased()
        let path = "assets/original.\(safeExtension)"
        let original = VersionRecord(
            parentID: nil,
            label: "原图",
            assetPath: path,
            isOriginal: true
        )
        assets = [path: data]
        manifest = ProjectManifest(
            id: manifest.id,
            title: URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent,
            createdAt: manifest.createdAt,
            updatedAt: Date(),
            originalFilename: filename,
            versions: [original],
            currentVersionID: original.id
        )
    }

    @discardableResult
    public mutating func addVersion(
        imageData: Data,
        label: String,
        transcript: String?,
        plan: EditPlan?
    ) -> VersionRecord {
        let id = UUID()
        let path = "versions/\(id.uuidString.lowercased()).jpg"
        let version = VersionRecord(
            id: id,
            parentID: currentVersion?.id,
            label: label,
            assetPath: path,
            transcript: transcript,
            plan: plan
        )
        assets[path] = imageData
        manifest.versions.append(version)
        manifest.currentVersionID = id
        manifest.updatedAt = Date()
        return version
    }

    public mutating func selectVersion(_ id: UUID) {
        guard manifest.versions.contains(where: { $0.id == id }) else { return }
        manifest.currentVersionID = id
        manifest.updatedAt = Date()
    }

    public mutating func undo() {
        guard let parentID = currentVersion?.parentID else { return }
        selectVersion(parentID)
    }

    public mutating func redo() {
        guard let currentID = currentVersion?.id,
              let child = manifest.versions.last(where: { $0.parentID == currentID }) else { return }
        selectVersion(child.id)
    }
}

private extension JSONEncoder {
    static var voiceEdit: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

private extension JSONDecoder {
    static var voiceEdit: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
