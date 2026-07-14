import AVFoundation
import Foundation

@MainActor
final class VoiceRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var level: Double = 0
    @Published private(set) var lastRecordingURL: URL?

    private let engine = AVAudioEngine()
    private var file: AVAudioFile?

    func start() async throws {
        guard !isRecording else { return }
        let granted = await requestPermission()
        guard granted else { throw RecorderError.permissionDenied }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw RecorderError.inputUnavailable
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("voiceedit-\(UUID().uuidString).caf")
        let audioFile = try AVAudioFile(forWriting: url, settings: format.settings)
        file = audioFile
        lastRecordingURL = url

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { [weak self] buffer, _ in
            do { try audioFile.write(from: buffer) } catch { return }
            guard let channel = buffer.floatChannelData?.pointee else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            var sum: Float = 0
            for index in 0..<count { sum += channel[index] * channel[index] }
            let rms = sqrt(sum / Float(count))
            let normalized = min(max(Double(rms) * 12, 0.04), 1)
            Task { @MainActor [weak self] in self?.level = normalized }
        }

        engine.prepare()
        try engine.start()
        isRecording = true
    }

    @discardableResult
    func stop() -> URL? {
        guard isRecording else { return lastRecordingURL }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        file = nil
        level = 0
        isRecording = false
        return lastRecordingURL
    }

    func cancel() {
        let url = stop()
        if let url { try? FileManager.default.removeItem(at: url) }
        lastRecordingURL = nil
    }

    private func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        default:
            return false
        }
    }
}

enum RecorderError: LocalizedError {
    case permissionDenied
    case inputUnavailable

    var errorDescription: String? {
        switch self {
        case .permissionDenied: return "没有麦克风权限，可使用右侧的模拟语音按钮。"
        case .inputUnavailable: return "没有可用的音频输入设备。"
        }
    }
}
