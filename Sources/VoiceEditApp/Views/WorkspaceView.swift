import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VoiceEditCore

struct WorkspaceView: View {
    @Binding var document: VoiceEditDocument

    @AppStorage("deleteAudioAfterTranscription") private var deleteAudioAfterTranscription = true
    @StateObject private var recorder = VoiceRecorder()
    @State private var phase: WorkspacePhase = .idle
    @State private var transcript = EditPlan.sample.sourceTranscript
    @State private var plan = EditPlan.sample
    @State private var comparePosition = 0.5
    @State private var zoom: CGFloat = 1
    @State private var errorMessage: String?
    @State private var processingTask: Task<Void, Never>?
    @State private var showingExportOptions = false
    @State private var personMaskOverlayData: Data?
    @State private var showsPersonMask = false

    private let planner = MockIntentPlanner()
    private let transcriber = AppleSpeechTranscriber()
    private let editPipeline = EditPipelineCoordinator()
    private let exportService = ImageExportService()
    private let personMaskService = VisionPersonMaskService()

    var body: some View {
        NavigationSplitView {
            ProjectSidebarView(
                document: $document,
                onImport: importImage
            )
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 250)
        } content: {
            ComparisonCanvasView(
                originalData: document.originalImageData,
                currentData: document.currentImageData,
                comparePosition: $comparePosition,
                zoom: $zoom,
                personMaskOverlayData: personMaskOverlayData,
                showsPersonMask: $showsPersonMask,
                onImport: importImage
            )
            .navigationSplitViewColumnWidth(min: 560, ideal: 760)
        } detail: {
            EditPlanInspectorView(
                plan: $plan,
                phase: phase,
                canGenerate: document.hasImage,
                onGenerate: processPlan,
                onCancel: cancelProcessing
            )
            .navigationSplitViewColumnWidth(min: 270, ideal: 310, max: 360)
        }
        .navigationSplitViewStyle(.balanced)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VoiceCommandBar(
                transcript: $transcript,
                phase: phase,
                isRecording: recorder.isRecording,
                level: recorder.level,
                onMicrophone: toggleRecording,
                onMockVoice: runMockVoice,
                onCreatePlan: createPlan
            )
            .padding(.horizontal, 34)
            .padding(.vertical, 14)
            .background(.ultraThinMaterial)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button(action: { document.undo() }) {
                    Label("撤销", systemImage: "arrow.uturn.backward")
                }
                .disabled(document.currentVersion?.parentID == nil)
                .keyboardShortcut("z", modifiers: .command)

                Button(action: { document.redo() }) {
                    Label("重做", systemImage: "arrow.uturn.forward")
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])

                Button(action: { showingExportOptions = true }) {
                    Label("导出", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!document.hasImage)
                .keyboardShortcut("e", modifiers: [.command, .shift])
            }
        }
        .alert("声修", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "未知错误")
        }
        .sheet(isPresented: $showingExportOptions) {
            ExportOptionsView(
                title: document.manifest.title,
                imageData: document.currentImageData,
                onCancel: { showingExportOptions = false },
                onExport: { options in
                    showingExportOptions = false
                    exportImage(options: options)
                }
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: .showDevelopmentSpec)) { _ in
            openDevelopmentSpec()
        }
        .onDisappear {
            processingTask?.cancel()
            recorder.cancel()
        }
    }

    private func importImage() {
        let panel = NSOpenPanel()
        panel.title = "导入照片"
        panel.prompt = "导入"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.jpeg, .png, .heic, .tiff]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let data = try Data(contentsOf: url)
            document.importImage(
                data: data,
                filename: url.lastPathComponent,
                fileExtension: url.pathExtension
            )
            phase = .idle
            comparePosition = 0.5
            zoom = 1
            personMaskOverlayData = nil
            showsPersonMask = false
        } catch {
            errorMessage = "导入失败：\(error.localizedDescription)"
        }
    }

    private func toggleRecording() {
        if recorder.isRecording {
            let url = recorder.stop()
            guard let url else { return }
            phase = .transcribing
            Task {
                defer {
                    if deleteAudioAfterTranscription {
                        try? FileManager.default.removeItem(at: url)
                    }
                }
                do {
                    let result = try await transcriber.transcribe(audioURL: url, locale: Locale(identifier: "zh-CN"))
                    transcript = result.text
                    phase = .planning
                    plan = try await planner.plan(transcript: result.text, imageContext: imageContext())
                    await refreshPersonMask()
                    phase = .awaitingConfirmation
                } catch {
                    phase = .failed(message: error.localizedDescription, retryable: true)
                    errorMessage = error.localizedDescription
                }
            }
        } else {
            Task {
                do {
                    try await recorder.start()
                    phase = .recording
                } catch {
                    phase = .failed(message: error.localizedDescription, retryable: true)
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func runMockVoice() {
        transcript = EditPlan.sample.sourceTranscript
        phase = .transcribing
        Task {
            try? await Task.sleep(nanoseconds: 380_000_000)
            await createPlanAsync()
        }
    }

    private func createPlan() {
        Task { await createPlanAsync() }
    }

    private func createPlanAsync() async {
        phase = .planning
        do {
            plan = try await planner.plan(transcript: transcript, imageContext: imageContext())
            await refreshPersonMask()
            phase = .awaitingConfirmation
        } catch {
            phase = .failed(message: error.localizedDescription, retryable: true)
            errorMessage = error.localizedDescription
        }
    }

    private func processPlan() {
        guard let source = document.currentImageData else { return }
        processingTask?.cancel()
        phase = .processing(progress: 0.08)
        processingTask = Task {
            do {
                try await Task.sleep(nanoseconds: 220_000_000)
                phase = .processing(progress: 0.35)
                let output = try await editPipeline.render(sourceData: source, plan: plan)
                try Task.checkCancellation()
                phase = .processing(progress: 0.82)
                try await Task.sleep(nanoseconds: 160_000_000)
                let number = document.manifest.versions.count
                document.addVersion(
                    imageData: output,
                    label: "版本 \(number)",
                    transcript: transcript,
                    plan: plan
                )
                comparePosition = 0.5
                showsPersonMask = false
                phase = .completed
            } catch is CancellationError {
                phase = .cancelled
            } catch {
                phase = .failed(message: error.localizedDescription, retryable: true)
                errorMessage = error.localizedDescription
            }
        }
    }

    private func cancelProcessing() {
        processingTask?.cancel()
        processingTask = nil
        phase = .cancelled
    }

    private func exportImage(options: ImageExportOptions) {
        guard let data = document.currentImageData else { return }
        let panel = NSSavePanel()
        panel.title = "导出图片"
        panel.nameFieldStringValue = "\(document.manifest.title)-VoiceEdit.\(options.format.fileExtension)"
        panel.allowedContentTypes = [options.format == .jpeg ? .jpeg : .png]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let output = try exportService.encode(sourceData: data, options: options)
            try output.write(to: url, options: .atomic)
        } catch {
            errorMessage = "导出失败：\(error.localizedDescription)"
        }
    }

    private func imageContext() -> ImageContext? {
        guard let data = document.currentImageData,
              let image = NSImage(data: data),
              let rep = image.representations.first else { return nil }
        return ImageContext(width: rep.pixelsWide, height: rep.pixelsHigh, semanticLabels: ["person", "sky", "background"])
    }

    private func refreshPersonMask() async {
        guard plan.operations.contains(where: {
            $0.isEnabled && $0.kind == .lockRegion && $0.target == .person
        }), let source = document.currentImageData else {
            personMaskOverlayData = nil
            showsPersonMask = false
            return
        }

        do {
            personMaskOverlayData = try await personMaskService.overlayPNG(sourceData: source)
            showsPersonMask = personMaskOverlayData != nil
        } catch {
            personMaskOverlayData = nil
            showsPersonMask = false
        }
    }

    private func openDevelopmentSpec() {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = packageRoot.appendingPathComponent("Docs/VoiceEdit_macOS_Development_Spec.html")
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        } else {
            errorMessage = "未找到开发规格文档。"
        }
    }
}

private struct ExportOptionsView: View {
    let title: String
    let imageData: Data?
    let onCancel: () -> Void
    let onExport: (ImageExportOptions) -> Void

    @State private var format: ImageExportFormat = .jpeg
    @State private var quality = 0.92
    @State private var maxDimension = 0
    @State private var preserveMetadata = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("导出图片")
                        .font(.title2.bold())
                    Text(imageSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "square.and.arrow.up")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
            }

            Form {
                Picker("格式", selection: $format) {
                    ForEach(ImageExportFormat.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }

                Picker("最长边", selection: $maxDimension) {
                    Text("原始尺寸").tag(0)
                    Text("4096 px").tag(4096)
                    Text("2048 px").tag(2048)
                    Text("1080 px").tag(1080)
                }

                if format == .jpeg {
                    HStack {
                        Text("质量")
                        Slider(value: $quality, in: 0.5...1)
                        Text("\(Int(quality * 100))%")
                            .monospacedDigit()
                            .frame(width: 42, alignment: .trailing)
                    }
                }

                Toggle("保留原图元数据（已移除方向标记）", isOn: $preserveMetadata)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("选择位置并导出") {
                    onExport(ImageExportOptions(
                        format: format,
                        quality: quality,
                        maxDimension: maxDimension == 0 ? nil : maxDimension,
                        preserveMetadata: preserveMetadata
                    ))
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 480)
    }

    private var imageSummary: String {
        guard let imageData,
              let image = NSImage(data: imageData),
              let representation = image.representations.first else {
            return "\(title)"
        }
        return "\(title) · \(representation.pixelsWide) × \(representation.pixelsHigh) px"
    }
}
