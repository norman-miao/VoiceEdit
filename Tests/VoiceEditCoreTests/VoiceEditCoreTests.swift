import AppKit
import XCTest
@testable import VoiceEditCore

final class VoiceEditCoreTests: XCTestCase {
    func testPlannerMapsChineseIntentToOperations() async throws {
        let plan = try await MockIntentPlanner().plan(
            transcript: "去掉后面的路人，天空通透一点，人物别动。",
            imageContext: nil
        )

        XCTAssertEqual(plan.operations.map(\.kind), [.removeObject, .enhanceSky, .lockRegion])
        XCTAssertEqual(plan.operations.map(\.target), [.backgroundPeople, .sky, .person])
    }

    func testVersionGraphUndoAndRedo() throws {
        var document = VoiceEditDocument()
        document.importImage(data: Data([1, 2, 3]), filename: "sample.jpg", fileExtension: "jpg")
        let originalID = try XCTUnwrap(document.currentVersion?.id)
        let edited = document.addVersion(
            imageData: Data([4, 5, 6]),
            label: "版本 1",
            transcript: "亮一点",
            plan: .sample
        )

        XCTAssertEqual(edited.parentID, originalID)
        XCTAssertEqual(document.originalImageData, Data([1, 2, 3]))
        document.undo()
        XCTAssertEqual(document.manifest.currentVersionID, originalID)
        document.redo()
        XCTAssertEqual(document.manifest.currentVersionID, edited.id)
    }

    func testDocumentPackageRoundTrip() throws {
        var document = VoiceEditDocument()
        document.importImage(data: Data([9, 8, 7]), filename: "roundtrip.png", fileExtension: "png")

        let wrapper = try document.packageFileWrapper()
        let restored = try VoiceEditDocument(fileWrapper: wrapper)

        XCTAssertEqual(restored.manifest.title, "roundtrip")
        XCTAssertEqual(restored.originalImageData, Data([9, 8, 7]))
    }

    func testCoreImageEngineProducesReadableImage() async throws {
        let image = NSImage(size: NSSize(width: 16, height: 16))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 16, height: 16)).fill()
        image.unlockFocus()

        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        let source = try XCTUnwrap(bitmap.representation(using: .jpeg, properties: [:]))
        let plan = EditPlan(
            sourceTranscript: "亮一点",
            operations: [EditOperation(kind: .exposure, title: "调整曝光", target: .wholeImage, strength: 0.7)]
        )

        let output = try await CoreImageEngine().render(sourceData: source, plan: plan)

        XCTAssertGreaterThan(output.count, 100)
        XCTAssertNotNil(NSImage(data: output))
    }

    func testCropOperationProducesRequestedAspectRatio() async throws {
        let source = try makeFixture(width: 80, height: 40)
        let plan = EditPlan(
            sourceTranscript: "裁成正方形",
            operations: [EditOperation(
                kind: .crop,
                title: "裁切画面",
                target: .wholeImage,
                strength: 1,
                aspectRatio: 1
            )]
        )

        let output = try await CoreImageEngine().render(sourceData: source, plan: plan)
        let representation = try XCTUnwrap(NSBitmapImageRep(data: output))

        XCTAssertEqual(representation.pixelsWide, representation.pixelsHigh)
    }

    func testPNGExportResizesLongestEdge() throws {
        let source = try makeFixture(width: 80, height: 40)
        let output = try ImageExportService().encode(
            sourceData: source,
            options: ImageExportOptions(format: .png, maxDimension: 32)
        )
        let representation = try XCTUnwrap(NSBitmapImageRep(data: output))

        XCTAssertEqual(representation.pixelsWide, 32)
        XCTAssertEqual(representation.pixelsHigh, 16)
    }

    func testPlannerRecognizesCropAndLocalAdjustments() async throws {
        let plan = try await MockIntentPlanner().plan(
            transcript: "提亮一点，增强对比和清晰度，裁成 16:9。",
            imageContext: nil
        )

        XCTAssertEqual(plan.operations.map(\.kind), [.exposure, .contrast, .sharpen, .crop])
        XCTAssertEqual(try XCTUnwrap(plan.operations.last?.aspectRatio), 16.0 / 9.0, accuracy: 0.0001)
    }

    func testPersonMaskServiceReturnsValidOverlayOrNoDetection() async throws {
        let source = try makeFixture(width: 80, height: 40)
        let overlay = try await VisionPersonMaskService().overlayPNG(sourceData: source)

        if let overlay {
            XCTAssertNotNil(NSImage(data: overlay))
        }
    }

    func testPipelineRunsLocalAndGenerativeOperations() async throws {
        let source = try makeFixture(width: 80, height: 40)
        let plan = EditPlan(
            sourceTranscript: "提亮并去掉路人",
            operations: [
                EditOperation(kind: .exposure, title: "提亮画面", target: .wholeImage, strength: 0.3),
                EditOperation(kind: .removeObject, title: "移除背景路人", target: .backgroundPeople, strength: 0.7)
            ]
        )

        let output = try await EditPipelineCoordinator().render(sourceData: source, plan: plan)

        XCTAssertNotNil(NSImage(data: output))
        XCTAssertNotEqual(output, source)
    }

    func testDocumentRejectsMissingVersionAsset() throws {
        var document = VoiceEditDocument()
        document.importImage(data: Data([1, 2, 3]), filename: "sample.jpg", fileExtension: "jpg")
        let wrapper = try document.packageFileWrapper()
        let manifestWrapper = try XCTUnwrap(wrapper.fileWrappers?["manifest.json"])
        let invalidWrapper = FileWrapper(directoryWithFileWrappers: ["manifest.json": manifestWrapper])

        XCTAssertThrowsError(try VoiceEditDocument(fileWrapper: invalidWrapper)) { error in
            guard case VoiceEditDocumentError.missingAsset("assets/original.jpg") = error else {
                return XCTFail("unexpected error: \(error)")
            }
        }
    }

    private func makeFixture(width: Int, height: Int) throws -> Data {
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
        image.unlockFocus()
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        return try XCTUnwrap(bitmap.representation(using: .jpeg, properties: [:]))
    }
}
