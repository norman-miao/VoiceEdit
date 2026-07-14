import SwiftUI
import VoiceEditCore

struct EditPlanInspectorView: View {
    @Binding var plan: EditPlan
    let phase: WorkspacePhase
    let canGenerate: Bool
    let onGenerate: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("编辑计划")
                    .font(.title3.bold())
                Spacer()
                Image(systemName: "sparkles")
                    .foregroundStyle(Color.accentColor)
            }

            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach($plan.operations) { $operation in
                        operationCard(operation: $operation)
                    }
                }
                .padding(.vertical, 2)
            }

            Divider()

            if case .processing(let progress) = phase {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("正在生成预览")
                        Spacer()
                        Text("\(Int(progress * 100))%")
                            .monospacedDigit()
                    }
                    .font(.caption)
                    ProgressView(value: progress)
                }

                Button("取消处理", role: .cancel, action: onCancel)
                    .frame(maxWidth: .infinity)
            } else {
                Button(action: onGenerate) {
                    Label("生成预览", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canGenerate || plan.operations.allSatisfy { !$0.isEnabled })
            }

            HStack {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                Text(phase.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private func operationCard(operation: Binding<EditOperation>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: operation.isEnabled) {
                Text(operation.wrappedValue.title)
                    .font(.subheadline.weight(.semibold))
            }
            HStack {
                Text("目标")
                    .foregroundStyle(.secondary)
                Text(operation.wrappedValue.target.displayName)
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.10), in: Capsule())
                Spacer()
                if operation.wrappedValue.kind.isGenerative {
                    Text("生成式 · Mock")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            .font(.caption)

            if operation.wrappedValue.kind != .lockRegion {
                HStack {
                    Text("强度")
                    Slider(value: operation.strength, in: 0...1)
                    Text("\(Int(operation.wrappedValue.strength * 100))%")
                        .monospacedDigit()
                        .frame(width: 38, alignment: .trailing)
                }
                .font(.caption)
            }
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 11))
        .overlay {
            RoundedRectangle(cornerRadius: 11)
                .stroke(.quaternary, lineWidth: 1)
        }
    }

    private var statusColor: Color {
        switch phase {
        case .failed: return .red
        case .recording: return .orange
        case .processing: return .blue
        case .completed: return .green
        default: return .secondary
        }
    }
}
