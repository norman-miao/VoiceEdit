import AppKit
import Foundation
import VoiceEditCore

@main
struct VoiceEditChecks {
    static func main() async throws {
        try await checkPlanner()
        try checkVersionGraph()
        try checkDocumentRoundTrip()
        try await checkCoreImageEngine()
        try await checkCropAndExport()
        try await checkPersonMaskFallback()
        print("VoiceEdit checks passed: 6/6")
    }

    private static func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw CheckError.failed(message) }
    }

    private static func checkPlanner() async throws {
        let plan = try await MockIntentPlanner().plan(
            transcript: "去掉后面的路人，天空通透一点，人物别动。",
            imageContext: nil
        )
        try require(plan.operations.map(\.kind) == [.removeObject, .enhanceSky, .lockRegion], "planner operations")
        try require(plan.operations.map(\.target) == [.backgroundPeople, .sky, .person], "planner targets")
    }

    private static func checkVersionGraph() throws {
        var document = VoiceEditDocument()
        document.importImage(data: Data([1, 2, 3]), filename: "sample.jpg", fileExtension: "jpg")
        let originalID = document.currentVersion?.id
        let version = document.addVersion(
            imageData: Data([4, 5, 6]),
            label: "版本 1",
            transcript: "亮一点",
            plan: EditPlan.sample
        )
        try require(version.parentID == originalID, "version parent")
        try require(document.originalImageData == Data([1, 2, 3]), "original preserved")
        document.undo()
        try require(document.manifest.currentVersionID == originalID, "undo")
        document.redo()
        try require(document.manifest.currentVersionID == version.id, "redo")
    }

    private static func checkDocumentRoundTrip() throws {
        var document = VoiceEditDocument()
        document.importImage(data: Data([9, 8, 7]), filename: "roundtrip.png", fileExtension: "png")
        let wrapper = try document.packageFileWrapper()
        let restored = try VoiceEditDocument(fileWrapper: wrapper)
        try require(restored.manifest.title == "roundtrip", "round-trip title")
        try require(restored.originalImageData == Data([9, 8, 7]), "round-trip asset")
    }

    private static func checkCoreImageEngine() async throws {
        let image = NSImage(size: NSSize(width: 16, height: 16))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 16, height: 16)).fill()
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let source = bitmap.representation(using: .jpeg, properties: [:]) else {
            throw CheckError.failed("fixture image")
        }
        let plan = EditPlan(
            sourceTranscript: "亮一点",
            operations: [EditOperation(kind: .exposure, title: "调整曝光", target: .wholeImage, strength: 0.7)]
        )
        let output = try await CoreImageEngine().render(sourceData: source, plan: plan)
        try require(output.count > 100 && NSImage(data: output) != nil, "image engine output")
    }

    private static func checkCropAndExport() async throws {
        let image = NSImage(size: NSSize(width: 80, height: 40))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 80, height: 40)).fill()
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let source = bitmap.representation(using: .jpeg, properties: [:]) else {
            throw CheckError.failed("crop fixture")
        }

        let cropPlan = EditPlan(
            sourceTranscript: "裁成正方形",
            operations: [EditOperation(
                kind: .crop,
                title: "裁切画面",
                target: .wholeImage,
                strength: 1,
                aspectRatio: 1
            )]
        )
        let cropped = try await CoreImageEngine().render(sourceData: source, plan: cropPlan)
        guard let croppedRep = NSBitmapImageRep(data: cropped) else {
            throw CheckError.failed("crop output")
        }
        try require(croppedRep.pixelsWide == croppedRep.pixelsHigh, "crop aspect ratio")

        let exported = try ImageExportService().encode(
            sourceData: source,
            options: ImageExportOptions(format: .png, maxDimension: 32)
        )
        guard let exportedRep = NSBitmapImageRep(data: exported) else {
            throw CheckError.failed("export output")
        }
        try require(exportedRep.pixelsWide == 32 && exportedRep.pixelsHigh == 16, "export dimensions")
    }

    private static func checkPersonMaskFallback() async throws {
        let image = NSImage(size: NSSize(width: 32, height: 32))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 32, height: 32)).fill()
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let source = bitmap.representation(using: .jpeg, properties: [:]) else {
            throw CheckError.failed("mask fixture")
        }
        let overlay = try await VisionPersonMaskService().overlayPNG(sourceData: source)
        if let overlay {
            try require(NSImage(data: overlay) != nil, "mask overlay")
        }
    }
}

enum CheckError: LocalizedError {
    case failed(String)
    var errorDescription: String? {
        switch self { case .failed(let message): return "Check failed: \(message)" }
    }
}
