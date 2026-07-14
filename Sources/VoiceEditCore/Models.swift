import Foundation

public struct NormalizedRect: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public enum TargetRegion: String, Codable, CaseIterable, Hashable, Sendable {
    case wholeImage
    case person
    case foreground
    case background
    case sky
    case backgroundPeople

    public var displayName: String {
        switch self {
        case .wholeImage: return "整张图"
        case .person: return "人物"
        case .foreground: return "前景"
        case .background: return "背景"
        case .sky: return "天空"
        case .backgroundPeople: return "背景路人"
        }
    }
}

public enum OperationKind: String, Codable, CaseIterable, Hashable, Sendable {
    case exposure
    case contrast
    case saturation
    case warmth
    case sharpen
    case crop
    case removeObject
    case replaceBackground
    case enhanceSky
    case lockRegion

    public var isGenerative: Bool {
        switch self {
        case .removeObject, .replaceBackground:
            return true
        default:
            return false
        }
    }
}

public enum OperationRisk: String, Codable, Hashable, Sendable {
    case low
    case medium
    case high
}

public struct EditOperation: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var kind: OperationKind
    public var title: String
    public var target: TargetRegion
    public var strength: Double
    public var isEnabled: Bool
    public var risk: OperationRisk
    public var prompt: String?
    public var aspectRatio: Double?

    public init(
        id: UUID = UUID(),
        kind: OperationKind,
        title: String,
        target: TargetRegion,
        strength: Double = 0.5,
        isEnabled: Bool = true,
        risk: OperationRisk = .low,
        prompt: String? = nil,
        aspectRatio: Double? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.target = target
        self.strength = min(max(strength, 0), 1)
        self.isEnabled = isEnabled
        self.risk = risk
        self.prompt = prompt
        self.aspectRatio = aspectRatio
    }
}

public struct EditPlan: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var sourceTranscript: String
    public var operations: [EditOperation]
    public var globalConstraints: [String]
    public var confidence: Double
    public var requiresConfirmation: Bool

    public init(
        id: UUID = UUID(),
        sourceTranscript: String,
        operations: [EditOperation],
        globalConstraints: [String] = [],
        confidence: Double = 1,
        requiresConfirmation: Bool = false
    ) {
        self.id = id
        self.sourceTranscript = sourceTranscript
        self.operations = operations
        self.globalConstraints = globalConstraints
        self.confidence = confidence
        self.requiresConfirmation = requiresConfirmation
    }

    public static let sample = EditPlan(
        sourceTranscript: "去掉后面的路人，天空通透一点，人物别动。",
        operations: [
            EditOperation(
                kind: .removeObject,
                title: "移除背景路人",
                target: .backgroundPeople,
                strength: 0.8,
                risk: .medium,
                prompt: "移除背景路人并自然补全街道"
            ),
            EditOperation(
                kind: .enhanceSky,
                title: "增强天空通透度",
                target: .sky,
                strength: 0.35
            ),
            EditOperation(
                kind: .lockRegion,
                title: "锁定人物",
                target: .person,
                strength: 1
            )
        ],
        globalConstraints: ["preserveIdentity", "preserveText"],
        confidence: 0.91
    )
}

public struct VersionRecord: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var parentID: UUID?
    public var label: String
    public var createdAt: Date
    public var assetPath: String
    public var transcript: String?
    public var plan: EditPlan?
    public var isOriginal: Bool

    public init(
        id: UUID = UUID(),
        parentID: UUID?,
        label: String,
        createdAt: Date = Date(),
        assetPath: String,
        transcript: String? = nil,
        plan: EditPlan? = nil,
        isOriginal: Bool = false
    ) {
        self.id = id
        self.parentID = parentID
        self.label = label
        self.createdAt = createdAt
        self.assetPath = assetPath
        self.transcript = transcript
        self.plan = plan
        self.isOriginal = isOriginal
    }
}

public struct ProjectManifest: Codable, Hashable, Sendable {
    public var schemaVersion: Int
    public var id: UUID
    public var title: String
    public var createdAt: Date
    public var updatedAt: Date
    public var originalFilename: String?
    public var versions: [VersionRecord]
    public var currentVersionID: UUID?

    public init(
        schemaVersion: Int = 1,
        id: UUID = UUID(),
        title: String = "未命名项目",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        originalFilename: String? = nil,
        versions: [VersionRecord] = [],
        currentVersionID: UUID? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.originalFilename = originalFilename
        self.versions = versions
        self.currentVersionID = currentVersionID
    }
}

public enum WorkspacePhase: Equatable, Sendable {
    case idle
    case recording
    case transcribing
    case planning
    case awaitingConfirmation
    case processing(progress: Double)
    case completed
    case failed(message: String, retryable: Bool)
    case cancelled

    public var displayName: String {
        switch self {
        case .idle: return "准备就绪"
        case .recording: return "正在聆听"
        case .transcribing: return "正在转写"
        case .planning: return "正在理解"
        case .awaitingConfirmation: return "等待确认"
        case .processing: return "正在处理"
        case .completed: return "已完成"
        case .failed: return "处理失败"
        case .cancelled: return "已取消"
        }
    }
}
