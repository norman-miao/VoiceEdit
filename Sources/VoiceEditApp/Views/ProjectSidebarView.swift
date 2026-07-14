import AppKit
import SwiftUI
import VoiceEditCore

struct ProjectSidebarView: View {
    @Binding var document: VoiceEditDocument
    let onImport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("项目")
                    .font(.headline)
                Spacer()
                Button(action: onImport) {
                    Image(systemName: "plus")
                }
                .buttonStyle(.bordered)
                .help("导入照片")
            }

            if document.manifest.versions.isEmpty {
                ContentUnavailableView {
                    Label("还没有照片", systemImage: "photo")
                } description: {
                    Text("导入一张照片开始修图")
                } actions: {
                    Button("导入照片", action: onImport)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(document.manifest.versions) { version in
                            VersionThumbnail(
                                version: version,
                                data: document.imageData(for: version),
                                isSelected: document.manifest.currentVersionID == version.id
                            )
                            .onTapGesture { document.selectVersion(version.id) }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Spacer(minLength: 0)

            Button(action: onImport) {
                Label("打开图片", systemImage: "folder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

private struct VersionThumbnail: View {
    let version: VersionRecord
    let data: Data?
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 7) {
            Group {
                if let data, let image = NSImage(data: data) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Rectangle().fill(.quaternary)
                        .overlay(Image(systemName: "photo"))
                }
            }
            .frame(height: 96)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.accentColor : .clear, lineWidth: 3)
            }

            HStack(spacing: 5) {
                if version.isOriginal {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                }
                Text(version.label)
                    .font(.caption)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
        }
        .contentShape(Rectangle())
        .accessibilityLabel(version.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
