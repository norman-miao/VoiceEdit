import SwiftUI
import VoiceEditCore

@main
struct VoiceEditApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: VoiceEditDocument()) { file in
            WorkspaceView(document: file.$document)
                .frame(minWidth: 1_080, minHeight: 680)
        }
        .commands {
            CommandGroup(after: .toolbar) {
                Divider()
                Button("显示开发规格") {
                    NotificationCenter.default.post(name: .showDevelopmentSpec, object: nil)
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
                .frame(width: 460, height: 260)
        }
    }
}

extension Notification.Name {
    static let showDevelopmentSpec = Notification.Name("VoiceEdit.showDevelopmentSpec")
}

struct SettingsView: View {
    @AppStorage("providerMode") private var providerMode = "mock"
    @AppStorage("deleteAudioAfterTranscription") private var deleteAudio = true

    var body: some View {
        Form {
            Picker("AI 服务", selection: $providerMode) {
                Text("Mock（本地演示）").tag("mock")
                Text("远程服务（待接入）").tag("remote")
            }
            Toggle("转写完成后删除临时音频", isOn: $deleteAudio)
            LabeledContent("项目格式", value: ".voiceedit v1")
            LabeledContent("处理模式", value: "本地优先")
        }
        .formStyle(.grouped)
        .padding()
    }
}
