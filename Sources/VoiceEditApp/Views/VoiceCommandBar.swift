import SwiftUI
import VoiceEditCore

struct VoiceCommandBar: View {
    @Binding var transcript: String
    let phase: WorkspacePhase
    let isRecording: Bool
    let level: Double
    let onMicrophone: () -> Void
    let onMockVoice: () -> Void
    let onCreatePlan: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "waveform.circle.fill")
                .font(.system(size: 42))
                .foregroundStyle(Color.accentColor)

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    TextField("说出你想怎么修改图片…", text: $transcript, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.body.weight(.medium))
                        .lineLimit(1...2)
                        .onSubmit(onCreatePlan)
                    statusBadge
                }

                WaveformView(level: level, active: isRecording)
                    .frame(height: 18)
            }

            Button(action: onCreatePlan) {
                Image(systemName: "text.magnifyingglass")
            }
            .buttonStyle(.bordered)
            .help("根据文本生成编辑计划")

            Button(action: onMockVoice) {
                Image(systemName: "sparkles")
            }
            .buttonStyle(.bordered)
            .help("模拟语音识别")

            Button(action: onMicrophone) {
                Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                    .font(.title2)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.circle)
            .tint(isRecording ? .red : .accentColor)
            .help(isRecording ? "停止录音" : "开始录音")
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.accentColor.opacity(0.22), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 16, y: 7)
        .frame(maxWidth: 900)
    }

    @ViewBuilder
    private var statusBadge: some View {
        Text(statusText)
            .font(.caption.weight(.semibold))
            .foregroundStyle(statusColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(statusColor.opacity(0.10), in: Capsule())
    }

    private var statusText: String {
        switch phase {
        case .recording: return "正在聆听"
        case .transcribing: return "正在转写"
        case .planning: return "正在理解"
        case .awaitingConfirmation: return "已听懂"
        case .processing: return "处理中"
        case .completed: return "已完成"
        case .failed: return "需要重试"
        default: return "可以说话"
        }
    }

    private var statusColor: Color {
        switch phase {
        case .recording: return .red
        case .failed: return .orange
        case .completed, .awaitingConfirmation: return .green
        default: return .accentColor
        }
    }
}

private struct WaveformView: View {
    let level: Double
    let active: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.08, paused: !active)) { context in
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<42, id: \.self) { index in
                    let phase = context.date.timeIntervalSinceReferenceDate * 7 + Double(index) * 0.47
                    let wave = (sin(phase) + 1) / 2
                    Capsule()
                        .fill(active ? Color.accentColor : Color.secondary.opacity(0.35))
                        .frame(width: 2.5, height: active ? 4 + (10 * max(level, 0.12) * wave) : 4)
                }
            }
            .animation(.easeOut(duration: 0.1), value: level)
        }
    }
}
