import Foundation
import Speech
import VoiceEditCore

final class AppleSpeechTranscriber: SpeechTranscribing, @unchecked Sendable {
    func transcribe(audioURL: URL, locale: Locale) async throws -> Transcript {
        let authorization = await requestAuthorization()
        guard authorization == .authorized else {
            throw AppleSpeechError.permissionDenied
        }

        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw AppleSpeechError.recognizerUnavailable
        }

        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition

        return try await withCheckedThrowingContinuation { continuation in
            let box = SpeechContinuationBox(continuation)
            recognizer.recognitionTask(with: request) { result, error in
                if let error {
                    box.resume(.failure(AppleSpeechError.recognitionFailed(error.localizedDescription)))
                    return
                }
                guard let result, result.isFinal else { return }

                let transcription = result.bestTranscription
                let segments = transcription.segments
                let confidence: Double
                if segments.isEmpty {
                    confidence = 0
                } else {
                    confidence = Double(segments.map(\.confidence).reduce(0, +)) / Double(segments.count)
                }
                box.resume(.success(Transcript(
                    text: transcription.formattedString,
                    localeIdentifier: locale.identifier,
                    confidence: confidence
                )))
            }
        }
    }

    private func requestAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }
}

private final class SpeechContinuationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Transcript, Error>?

    init(_ continuation: CheckedContinuation<Transcript, Error>) {
        self.continuation = continuation
    }

    func resume(_ result: Result<Transcript, Error>) {
        lock.lock()
        guard let continuation else {
            lock.unlock()
            return
        }
        self.continuation = nil
        lock.unlock()

        switch result {
        case .success(let transcript): continuation.resume(returning: transcript)
        case .failure(let error): continuation.resume(throwing: error)
        }
    }
}

enum AppleSpeechError: LocalizedError {
    case permissionDenied
    case recognizerUnavailable
    case recognitionFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "没有语音识别权限。你仍可在输入框中直接输入修图需求。"
        case .recognizerUnavailable:
            return "当前语音识别服务不可用，请稍后重试或直接输入文字。"
        case .recognitionFailed(let message):
            return "语音转写失败：\(message)"
        }
    }
}
