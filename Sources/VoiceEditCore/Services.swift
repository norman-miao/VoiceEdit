import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

public struct Transcript: Codable, Hashable, Sendable {
    public var text: String
    public var localeIdentifier: String
    public var confidence: Double

    public init(text: String, localeIdentifier: String = "zh-CN", confidence: Double = 1) {
        self.text = text
        self.localeIdentifier = localeIdentifier
        self.confidence = confidence
    }
}

public struct ImageContext: Codable, Hashable, Sendable {
    public var width: Int
    public var height: Int
    public var semanticLabels: [String]

    public init(width: Int, height: Int, semanticLabels: [String] = []) {
        self.width = width
        self.height = height
        self.semanticLabels = semanticLabels
    }
}

public protocol SpeechTranscribing: Sendable {
    func transcribe(audioURL: URL, locale: Locale) async throws -> Transcript
}

public protocol IntentPlanning: Sendable {
    func plan(transcript: String, imageContext: ImageContext?) async throws -> EditPlan
}

public protocol LocalImageEditing: Sendable {
    func render(sourceData: Data, plan: EditPlan) async throws -> Data
}

public protocol GenerativeImageEditing: Sendable {
    func render(sourceData: Data, plan: EditPlan) async throws -> Data
}

public enum ImageExportFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case jpeg
    case png

    public var id: String { rawValue }
    public var displayName: String { self == .jpeg ? "JPEG" : "PNG" }
    public var fileExtension: String { self == .jpeg ? "jpg" : "png" }
}

public struct ImageExportOptions: Hashable, Sendable {
    public var format: ImageExportFormat
    public var quality: Double
    public var maxDimension: Int?
    public var preserveMetadata: Bool

    public init(
        format: ImageExportFormat = .jpeg,
        quality: Double = 0.92,
        maxDimension: Int? = nil,
        preserveMetadata: Bool = false
    ) {
        self.format = format
        self.quality = min(max(quality, 0.1), 1)
        self.maxDimension = maxDimension
        self.preserveMetadata = preserveMetadata
    }
}

public struct MockSpeechTranscriber: SpeechTranscribing {
    public init() {}

    public func transcribe(audioURL: URL, locale: Locale) async throws -> Transcript {
        try await Task.sleep(nanoseconds: 500_000_000)
        return Transcript(
            text: "去掉后面的路人，天空通透一点，人物别动。",
            localeIdentifier: locale.identifier,
            confidence: 0.96
        )
    }
}

public struct MockIntentPlanner: IntentPlanning {
    public init() {}

    public func plan(transcript: String, imageContext: ImageContext?) async throws -> EditPlan {
        try await Task.sleep(nanoseconds: 450_000_000)
        let normalized = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        var operations: [EditOperation] = []

        if normalized.contains("路人") || normalized.contains("去掉") {
            operations.append(EditOperation(
                kind: .removeObject,
                title: "移除背景路人",
                target: .backgroundPeople,
                strength: 0.8,
                risk: .medium,
                prompt: "移除背景路人并自然补全背景"
            ))
        }
        if normalized.contains("天空") || normalized.contains("通透") {
            operations.append(EditOperation(
                kind: .enhanceSky,
                title: "增强天空通透度",
                target: .sky,
                strength: 0.35
            ))
        }
        if normalized.contains("人物别动") || normalized.contains("人物不动") {
            operations.append(EditOperation(
                kind: .lockRegion,
                title: "锁定人物",
                target: .person,
                strength: 1
            ))
        }
        if normalized.contains("亮") || normalized.contains("暗") || normalized.contains("曝光") {
            operations.append(EditOperation(
                kind: .exposure,
                title: normalized.contains("暗") ? "降低曝光" : "提亮画面",
                target: .wholeImage,
                strength: 0.35,
                prompt: normalized.contains("暗") ? "decrease" : "increase"
            ))
        }
        if normalized.contains("对比") || normalized.contains("层次") {
            operations.append(EditOperation(kind: .contrast, title: "增强对比度", target: .wholeImage, strength: 0.35))
        }
        if normalized.contains("饱和") || normalized.contains("鲜艳") || normalized.contains("颜色更浓") {
            operations.append(EditOperation(kind: .saturation, title: "增强饱和度", target: .wholeImage, strength: 0.3))
        }
        if normalized.contains("暖") || normalized.contains("冷一点") || normalized.contains("偏冷") {
            operations.append(EditOperation(
                kind: .warmth,
                title: normalized.contains("冷") ? "降低色温" : "增加暖色",
                target: .wholeImage,
                strength: 0.3,
                prompt: normalized.contains("冷") ? "decrease" : "increase"
            ))
        }
        if normalized.contains("锐化") || normalized.contains("清晰") || normalized.contains("细节") {
            operations.append(EditOperation(kind: .sharpen, title: "增强清晰度", target: .wholeImage, strength: 0.35))
        }

        let cropRatio: Double?
        if normalized.contains("16:9") || normalized.contains("16比9") {
            cropRatio = 16.0 / 9.0
        } else if normalized.contains("4:3") || normalized.contains("4比3") {
            cropRatio = 4.0 / 3.0
        } else if normalized.contains("3:4") || normalized.contains("3比4") {
            cropRatio = 3.0 / 4.0
        } else if normalized.contains("正方形") || normalized.contains("1:1") || normalized.contains("1比1") {
            cropRatio = 1
        } else {
            cropRatio = nil
        }
        if let cropRatio {
            operations.append(EditOperation(
                kind: .crop,
                title: "裁切画面",
                target: .wholeImage,
                strength: 1,
                aspectRatio: cropRatio
            ))
        }
        if operations.isEmpty {
            operations = EditPlan.sample.operations
        }

        return EditPlan(
            sourceTranscript: normalized,
            operations: operations,
            globalConstraints: ["preserveIdentity", "preserveText"],
            confidence: 0.91
        )
    }
}

public final class CoreImageEngine: LocalImageEditing, @unchecked Sendable {
    private let context: CIContext

    public init() {
        self.context = CIContext(options: [
            .cacheIntermediates: true,
            .useSoftwareRenderer: false
        ])
    }

    public func render(sourceData: Data, plan: EditPlan) async throws -> Data {
        try await Task.detached(priority: .userInitiated) { [context] in
            guard var image = CIImage(data: sourceData, options: [.applyOrientationProperty: true]) else {
                throw ImageEngineError.invalidImage
            }
            var protectedOriginal = image
            var personMask: CIImage?
            if plan.operations.contains(where: {
                $0.isEnabled && $0.kind == .lockRegion && $0.target == .person
            }) {
                personMask = try? makePersonMask(sourceData: sourceData, matching: image.extent)
            }

            for operation in plan.operations where operation.isEnabled {
                try Task.checkCancellation()
                let strength = Float(operation.strength)
                switch operation.kind {
                case .exposure:
                    let filter = CIFilter.exposureAdjust()
                    filter.inputImage = image
                    filter.ev = operation.prompt == "decrease" ? -strength * 1.2 : strength * 1.2
                    image = filter.outputImage ?? image
                case .contrast:
                    let filter = CIFilter.colorControls()
                    filter.inputImage = image
                    filter.contrast = 1 + strength * 0.25
                    image = filter.outputImage ?? image
                case .saturation:
                    let filter = CIFilter.colorControls()
                    filter.inputImage = image
                    filter.saturation = 1 + strength * 0.35
                    image = filter.outputImage ?? image
                case .warmth:
                    let filter = CIFilter.temperatureAndTint()
                    filter.inputImage = image
                    filter.neutral = CIVector(x: 6500, y: 0)
                    let direction: CGFloat = operation.prompt == "decrease" ? -1 : 1
                    filter.targetNeutral = CIVector(x: 6500 - direction * CGFloat(strength) * 900, y: 0)
                    image = filter.outputImage ?? image
                case .sharpen:
                    let filter = CIFilter.sharpenLuminance()
                    filter.inputImage = image
                    filter.sharpness = strength * 0.8
                    image = filter.outputImage ?? image
                case .enhanceSky:
                    let filter = CIFilter.colorControls()
                    filter.inputImage = image
                    filter.saturation = 1 + strength * 0.25
                    filter.contrast = 1 + strength * 0.12
                    filter.brightness = strength * 0.02
                    image = filter.outputImage ?? image
                case .removeObject:
                    // Batch 1 uses a visibly polished mock preview. A real provider replaces this operation.
                    let filter = CIFilter.vibrance()
                    filter.inputImage = image
                    filter.amount = strength * 0.16
                    image = filter.outputImage ?? image
                case .replaceBackground:
                    // The local demo provider uses a visible, deterministic placeholder.
                    let filter = CIFilter.vignette()
                    filter.inputImage = image
                    filter.intensity = strength * 0.75
                    filter.radius = 1.8
                    image = filter.outputImage ?? image
                case .crop:
                    guard let ratio = operation.aspectRatio, ratio > 0 else { break }
                    let extent = image.extent
                    let currentRatio = extent.width / extent.height
                    let cropSize: CGSize
                    if currentRatio > ratio {
                        cropSize = CGSize(width: extent.height * ratio, height: extent.height)
                    } else {
                        cropSize = CGSize(width: extent.width, height: extent.width / ratio)
                    }
                    let cropRect = CGRect(
                        x: extent.midX - cropSize.width / 2,
                        y: extent.midY - cropSize.height / 2,
                        width: cropSize.width,
                        height: cropSize.height
                    ).integral
                    image = image.cropped(to: cropRect)
                        .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
                    protectedOriginal = protectedOriginal.cropped(to: cropRect)
                        .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
                    personMask = personMask?
                        .cropped(to: cropRect)
                        .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
                case .lockRegion:
                    break
                }
            }

            if let personMask {
                let blend = CIFilter.blendWithMask()
                blend.inputImage = protectedOriginal
                blend.backgroundImage = image
                blend.maskImage = personMask
                image = blend.outputImage ?? image
            }

            guard let cgImage = context.createCGImage(image, from: image.extent) else {
                throw ImageEngineError.renderFailed
            }
            let bitmap = NSBitmapImageRep(cgImage: cgImage)
            guard let data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.92]) else {
                throw ImageEngineError.encodingFailed
            }
            return data
        }.value
    }
}

public struct MockGenerativeEditProvider: GenerativeImageEditing {
    private let engine = CoreImageEngine()

    public init() {}

    public func render(sourceData: Data, plan: EditPlan) async throws -> Data {
        try await Task.sleep(nanoseconds: 180_000_000)
        try Task.checkCancellation()
        return try await engine.render(sourceData: sourceData, plan: plan)
    }
}

public final class EditPipelineCoordinator: LocalImageEditing, @unchecked Sendable {
    private let localEngine: any LocalImageEditing
    private let generativeProvider: any GenerativeImageEditing

    public init(
        localEngine: any LocalImageEditing = CoreImageEngine(),
        generativeProvider: any GenerativeImageEditing = MockGenerativeEditProvider()
    ) {
        self.localEngine = localEngine
        self.generativeProvider = generativeProvider
    }

    public func render(sourceData: Data, plan: EditPlan) async throws -> Data {
        try Task.checkCancellation()
        let protection = plan.operations.filter { $0.isEnabled && $0.kind == .lockRegion }
        let localOperations = plan.operations.filter { $0.isEnabled && !$0.kind.isGenerative }
        let generativeOperations = plan.operations.filter { $0.isEnabled && $0.kind.isGenerative }

        var output = sourceData
        if localOperations.contains(where: { $0.kind != .lockRegion }) {
            let localPlan = EditPlan(
                sourceTranscript: plan.sourceTranscript,
                operations: localOperations,
                globalConstraints: plan.globalConstraints,
                confidence: plan.confidence,
                requiresConfirmation: plan.requiresConfirmation
            )
            output = try await localEngine.render(sourceData: output, plan: localPlan)
        }

        try Task.checkCancellation()
        if !generativeOperations.isEmpty {
            let generativePlan = EditPlan(
                sourceTranscript: plan.sourceTranscript,
                operations: generativeOperations + protection,
                globalConstraints: plan.globalConstraints,
                confidence: plan.confidence,
                requiresConfirmation: plan.requiresConfirmation
            )
            output = try await generativeProvider.render(sourceData: output, plan: generativePlan)
        }
        return output
    }
}

public final class VisionPersonMaskService: @unchecked Sendable {
    private let context = CIContext(options: [.cacheIntermediates: false])

    public init() {}

    public func overlayPNG(sourceData: Data) async throws -> Data? {
        try await Task.detached(priority: .userInitiated) { [context] in
            guard let sourceImage = CIImage(data: sourceData, options: [.applyOrientationProperty: true]),
                  let mask = try makePersonMask(sourceData: sourceData, matching: sourceImage.extent) else {
                return nil
            }

            let extent = sourceImage.extent.integral
            let orange = CIImage(color: CIColor(red: 1, green: 0.38, blue: 0.05, alpha: 0.58))
                .cropped(to: extent)
            let clear = CIImage(color: .clear).cropped(to: extent)
            let blend = CIFilter.blendWithAlphaMask()
            blend.inputImage = orange
            blend.backgroundImage = clear
            blend.maskImage = mask
            guard let overlay = blend.outputImage,
                  let cgImage = context.createCGImage(overlay, from: extent) else {
                throw ImageEngineError.renderFailed
            }
            let bitmap = NSBitmapImageRep(cgImage: cgImage)
            return bitmap.representation(using: .png, properties: [:])
        }.value
    }
}

private func makePersonMask(sourceData: Data, matching extent: CGRect) throws -> CIImage? {
    let request = VNGeneratePersonSegmentationRequest()
    request.qualityLevel = .balanced
    request.outputPixelFormat = kCVPixelFormatType_OneComponent8
    let handler = VNImageRequestHandler(data: sourceData, options: [:])
    try handler.perform([request])
    guard let pixelBuffer = request.results?.first?.pixelBuffer else { return nil }

    let rawMask = CIImage(cvPixelBuffer: pixelBuffer)
    guard rawMask.extent.width > 0, rawMask.extent.height > 0 else { return nil }
    let scaleX = extent.width / rawMask.extent.width
    let scaleY = extent.height / rawMask.extent.height
    return rawMask
        .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        .cropped(to: extent)
}

public final class ImageExportService: @unchecked Sendable {
    private let context = CIContext(options: [.cacheIntermediates: false])

    public init() {}

    public func encode(sourceData: Data, options: ImageExportOptions) throws -> Data {
        guard let source = CGImageSourceCreateWithData(sourceData as CFData, nil),
              var image = CIImage(data: sourceData, options: [.applyOrientationProperty: true]) else {
            throw ImageEngineError.invalidImage
        }

        if let maxDimension = options.maxDimension, maxDimension > 0 {
            let longestSide = max(image.extent.width, image.extent.height)
            let scale = min(1, CGFloat(maxDimension) / max(longestSide, 1))
            if scale < 1 {
                let filter = CIFilter.lanczosScaleTransform()
                filter.inputImage = image
                filter.scale = Float(scale)
                filter.aspectRatio = 1
                image = filter.outputImage ?? image
            }
        }

        let extent = image.extent.integral
        guard let cgImage = context.createCGImage(image, from: extent) else {
            throw ImageEngineError.renderFailed
        }

        let output = NSMutableData()
        let contentType: UTType = options.format == .jpeg ? .jpeg : .png
        guard let destination = CGImageDestinationCreateWithData(
            output,
            contentType.identifier as CFString,
            1,
            nil
        ) else {
            throw ImageEngineError.encodingFailed
        }

        var properties: [CFString: Any] = [:]
        if options.preserveMetadata,
           let sourceProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            properties = sourceProperties
        }
        properties[kCGImagePropertyOrientation] = 1
        if options.format == .jpeg {
            properties[kCGImageDestinationLossyCompressionQuality] = options.quality
        }

        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageEngineError.encodingFailed
        }
        return output as Data
    }
}

public enum ImageEngineError: LocalizedError {
    case invalidImage
    case renderFailed
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .invalidImage: return "无法读取图片。"
        case .renderFailed: return "图片渲染失败。"
        case .encodingFailed: return "图片编码失败。"
        }
    }
}
