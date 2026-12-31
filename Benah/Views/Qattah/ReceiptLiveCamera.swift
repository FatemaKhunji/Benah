// ReceiptLiveCamera.swift
// Task R1: the camera for scanning a receipt. There is no shutter button: it says what to
// change, one short thing at a time, and takes the photo by itself when everything is right.
// (ReceiptCamera, Apple's own, is still used for payment proofs.)

import AVFoundation
import SwiftUI

struct ReceiptLiveCamera: View {
    /// The rows read from the receipt.
    let onFinish: ([String]) -> Void
    let onCancel: () -> Void

    static var isAvailable: Bool { ReceiptCameraEngine.device != nil }

    @State private var viewModel = ReceiptCameraViewModel()
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isReady: Bool { viewModel.direction == .ready || viewModel.stage == .reading }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if viewModel.stage == .noPermission {
                noPermission
            } else {
                CameraPreview(engine: viewModel.engine)
                    .overlay { outline }
                    .overlay { if viewModel.stage != .looking { Color.black.opacity(0.45) } }
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            }
            VStack(spacing: Space.s16) {
                topBar
                Spacer()
                switch viewModel.stage {
                case .looking, .reading: direction
                case .review: review
                case .noPermission: EmptyView()
                }
            }
            .padding(Space.s20)
        }
        .statusBarHidden()
        .sensoryFeedback(.success, trigger: viewModel.stage) { _, new in new == .reading }
        .task { await viewModel.start() }
        .onDisappear { viewModel.stop() }
        .onChange(of: viewModel.finished) { _, rows in
            if let rows { onFinish(rows) }
        }
    }

    // MARK: Pieces

    private var topBar: some View {
        HStack {
            roundButton(.close, isOn: false, label: "Close", action: onCancel)
            Spacer()
            if viewModel.hasLight, viewModel.stage == .looking {
                roundButton(.flash, isOn: viewModel.isLightOn, label: viewModel.isLightOn ? "Turn the light off" : "Turn the light on") {
                    viewModel.toggleLight()
                }
            }
        }
    }

    private func roundButton(_ icon: BenahIcon, isOn: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            BenahIconView(icon, size: 20)
                .foregroundStyle(isOn ? Color.black : Color.white)
                .frame(width: 48, height: 48)
                .background(isOn ? Color.white : Color.black.opacity(0.55), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// The one thing to do now.
    private var direction: some View {
        HStack(spacing: Space.s8) {
            if viewModel.stage == .reading {
                ProgressView().tint(.white)
            } else if isReady {
                BenahIconView(.check, size: 18)
            }
            Text(viewModel.message)
                .benahFont(.bodyMStrong)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, Space.s20)
        .padding(.vertical, Space.s12)
        .background(isReady ? Color.benah.qattahSolid : Color.black.opacity(0.7),
                    in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: viewModel.message)
        .padding(.bottom, Space.s24)
    }

    /// The edges of the paper it sees.
    private var outline: some View {
        GeometryReader { space in
            if let corners = viewModel.corners, viewModel.stage == .looking {
                PaperOutline(points: corners.map { place($0, in: space.size) })
                    .stroke(isReady ? Color.benah.qattah : Color.white, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
            }
        }
    }

    /// The whole picture is shown, in the middle of the screen: what you see is what is taken.
    private func place(_ point: CGPoint, in space: CGSize) -> CGPoint {
        let picture = viewModel.pictureSize
        guard picture.width > 0, picture.height > 0 else { return .zero }
        let scale = min(space.width / picture.width, space.height / picture.height)
        return CGPoint(x: point.x * picture.width * scale + (space.width - picture.width * scale) / 2,
                       y: point.y * picture.height * scale + (space.height - picture.height * scale) / 2)
    }

    private var review: some View {
        VStack(spacing: Space.s12) {
            Text("The numbers don't quite add up")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("Is there more of the receipt? Or use it and fix a line yourself.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            Button("Use it") { viewModel.use() }
                .buttonStyle(.benah(.primary))
            Button("Scan the next part") { viewModel.scanNextPart() }
                .buttonStyle(.benah(.secondary))
            Button("Take it again") { viewModel.takeAgain() }
                .buttonStyle(.benah(.tertiary))
        }
        .multilineTextAlignment(.center)
        .benahCard()
        .frame(maxWidth: 480)
    }

    private var noPermission: some View {
        VStack(spacing: Space.s16) {
            Text("Benah can't use the camera yet")
                .benahFont(.title3)
            Text("Allow it in Settings, or go back and choose a photo.")
                .benahFont(.bodyM)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.benah(.primary, size: .small))
        }
        .foregroundStyle(Color.white)
        .multilineTextAlignment(.center)
        .padding(Space.s32)
    }
}

private struct PaperOutline: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines(points)
            path.closeSubpath()
        }
    }
}

/// What the camera sees.
private struct CameraPreview: UIViewRepresentable {
    let engine: ReceiptCameraEngine

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = engine.session
        view.previewLayer.videoGravity = .resizeAspect
        engine.follow(view.previewLayer)
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}
}
