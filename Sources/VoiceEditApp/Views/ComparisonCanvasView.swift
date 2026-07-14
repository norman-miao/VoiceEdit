import AppKit
import SwiftUI

struct ComparisonCanvasView: View {
    let originalData: Data?
    let currentData: Data?
    @Binding var comparePosition: Double
    @Binding var zoom: CGFloat
    let personMaskOverlayData: Data?
    @Binding var showsPersonMask: Bool
    let onImport: () -> Void

    @GestureState private var gestureZoom: CGFloat = 1
    @State private var panOffset: CGSize = .zero
    @State private var panAtDragStart: CGSize = .zero
    @State private var dragMode: CanvasDragMode?

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            if let originalData,
               let currentData,
               let original = NSImage(data: originalData),
               let current = NSImage(data: currentData) {
                GeometryReader { proxy in
                    let size = proxy.size
                    ZStack {
                        image(current)
                        image(original)
                            .mask(alignment: .leading) {
                                Rectangle()
                                    .frame(width: max(0, size.width * comparePosition))
                            }

                        if showsPersonMask,
                           let personMaskOverlayData,
                           let overlay = NSImage(data: personMaskOverlayData) {
                            image(overlay)
                                .allowsHitTesting(false)
                        }

                        Rectangle()
                            .fill(.white.opacity(0.95))
                            .frame(width: 2)
                            .shadow(radius: 2)
                            .position(x: size.width * comparePosition, y: size.height / 2)

                        Image(systemName: "arrow.left.and.right.circle.fill")
                            .font(.title)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.primary, .white)
                            .position(x: size.width * comparePosition, y: size.height / 2)
                    }
                    .clipped()
                    .overlay(alignment: .topLeading) { badge("处理前") }
                    .overlay(alignment: .topTrailing) { badge("处理后") }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if dragMode == nil {
                                    let dividerX = size.width * comparePosition
                                    dragMode = abs(value.startLocation.x - dividerX) <= 30 ? .comparison : .pan
                                    panAtDragStart = panOffset
                                }

                                switch dragMode {
                                case .comparison:
                                    comparePosition = min(max(value.location.x / max(size.width, 1), 0), 1)
                                case .pan where zoom > 1:
                                    panOffset = clampedPan(
                                        CGSize(
                                            width: panAtDragStart.width + value.translation.width,
                                            height: panAtDragStart.height + value.translation.height
                                        ),
                                        in: size
                                    )
                                default:
                                    break
                                }
                            }
                            .onEnded { _ in
                                dragMode = nil
                                panAtDragStart = panOffset
                            }
                    )
                    .simultaneousGesture(
                        MagnificationGesture()
                            .updating($gestureZoom) { value, state, _ in state = value }
                            .onEnded { value in
                                zoom = min(max(zoom * value, 0.5), 4)
                                if zoom <= 1 { panOffset = .zero }
                                panOffset = clampedPan(panOffset, in: size)
                            }
                    )
                }
                .onChange(of: currentData) { _, _ in
                    panOffset = .zero
                }
                .padding(16)
                .overlay(alignment: .bottom) {
                    zoomControls
                        .padding(.bottom, 26)
                }
            } else {
                ContentUnavailableView {
                    Label("导入照片开始修图", systemImage: "photo.badge.plus")
                } description: {
                    Text("支持 JPG、PNG、HEIC 和 TIFF")
                } actions: {
                    Button("选择照片", action: onImport)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func image(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .scaledToFit()
            .scaleEffect(zoom * gestureZoom)
            .offset(panOffset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 7))
            .foregroundStyle(.white)
            .padding(26)
    }

    private var zoomControls: some View {
        HStack(spacing: 12) {
            Button {
                zoom = max(0.5, zoom - 0.25)
                if zoom <= 1 { panOffset = .zero }
            } label: { Image(systemName: "minus") }
            Text("\(Int(zoom * 100))%")
                .font(.caption.monospacedDigit())
                .frame(width: 48)
            Button { zoom = min(4, zoom + 0.25) } label: { Image(systemName: "plus") }
            Divider().frame(height: 18)
            if personMaskOverlayData != nil {
                Button {
                    showsPersonMask.toggle()
                } label: {
                    Image(systemName: showsPersonMask ? "person.crop.circle.fill" : "person.crop.circle")
                }
                .help(showsPersonMask ? "隐藏人物保护区" : "显示人物保护区")
                Divider().frame(height: 18)
            }
            Button {
                zoom = 1
                panOffset = .zero
            } label: {
                Label("适合", systemImage: "arrow.up.left.and.arrow.down.right")
                    .labelStyle(.iconOnly)
            }
            .help("适合窗口")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 15)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .shadow(radius: 8, y: 3)
    }

    private func clampedPan(_ proposed: CGSize, in size: CGSize) -> CGSize {
        let effectiveZoom = max(zoom * gestureZoom, 1)
        let maxX = size.width * (effectiveZoom - 1) / 2
        let maxY = size.height * (effectiveZoom - 1) / 2
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }
}

private enum CanvasDragMode: Equatable {
    case comparison
    case pan
}
