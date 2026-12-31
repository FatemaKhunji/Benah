// ReceiptCameraEngine.swift
// Task R1: runs the camera for ReceiptLiveCamera. Looks at about eight pictures a second, asks
// ReceiptGuide what to say, and takes the photo by itself when the guide is happy.
//
// 📘 Learning note: threads
// Everything the camera does happens on `queue`, never on the main thread, or the screen
// would stutter. `onLook` and `onPhoto` are called on the main thread, ready for SwiftUI.

import AVFoundation
import UIKit
import Vision

final class ReceiptCameraEngine: NSObject, @unchecked Sendable {
    /// What the screen shows of one picture.
    struct Seen {
        var direction: ReceiptGuide.Direction
        var corners: [CGPoint]?
        /// The size of the picture, to draw the corners in the right place.
        var size: CGSize
    }

    static let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)

    let session = AVCaptureSession()
    /// Set before `start`, and called on the main thread.
    var onLook: ((Seen) -> Void)?
    var onPhoto: ((UIImage?) -> Void)?

    private let queue = DispatchQueue(label: "benah.receipt-camera")
    private let video = AVCaptureVideoDataOutput()
    private let photo = AVCapturePhotoOutput()

    // Only used on `queue`.
    private var guide = ReceiptGuide()
    private var isSetUp = false
    private var isLooking = true
    private var lastLook = 0.0
    private var angle: CGFloat = 90

    // Only used on the main thread.
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var rotationObserver: NSKeyValueObservation?

    // MARK: Starting and stopping

    func start() {
        queue.async { [self] in
            if !isSetUp { setUp() }
            guard isSetUp, !session.isRunning else { return }
            session.startRunning()
        }
    }

    func stop() {
        queue.async { [self] in
            isLooking = false
            if session.isRunning { session.stopRunning() } // also turns the light off
        }
    }

    private func setUp() {
        guard let device = Self.device, let input = try? AVCaptureDeviceInput(device: device) else { return }
        session.beginConfiguration()
        session.sessionPreset = .photo
        if session.canAddInput(input) { session.addInput(input) }
        video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)]
        video.alwaysDiscardsLateVideoFrames = true
        video.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(video) { session.addOutput(video) }
        if session.canAddOutput(photo) { session.addOutput(photo) }
        session.commitConfiguration()
        if (try? device.lockForConfiguration()) != nil {
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            device.unlockForConfiguration()
        }
        isSetUp = true
        turnOutputs()
        DispatchQueue.main.async { [self] in turnPreview() }
    }

    // MARK: The iPad can be held any way round

    /// Main thread: keeps the preview and the pictures upright.
    func follow(_ layer: AVCaptureVideoPreviewLayer) {
        guard let device = Self.device else { return }
        previewLayer = layer
        let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        self.rotation = rotation
        rotationObserver = rotation.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.turnPreview() }
        }
    }

    private func turnPreview() {
        guard let rotation else { return }
        let newAngle = rotation.videoRotationAngleForHorizonLevelPreview
        if let connection = previewLayer?.connection, connection.isVideoRotationAngleSupported(newAngle) {
            connection.videoRotationAngle = newAngle
        }
        queue.async { [self] in
            angle = newAngle
            turnOutputs()
        }
    }

    private func turnOutputs() {
        for connection in [video.connection(with: .video), photo.connection(with: .video)].compactMap({ $0 })
        where connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
    }

    // MARK: What the screen asks for

    func setLight(_ isOn: Bool) {
        queue.async {
            guard let device = Self.device, device.hasTorch, (try? device.lockForConfiguration()) != nil else { return }
            device.torchMode = isOn ? .on : .off
            device.unlockForConfiguration()
        }
    }

    /// Looks for the receipt again after a photo. `nextPart`: the rest of a long receipt.
    func lookAgain(_ reason: ReceiptPhotoTip? = nil, nextPart: Bool = false) {
        queue.async { [self] in
            if nextPart { guide.allowsCutOff = true }
            guide.startAgain(reason, at: CACurrentMediaTime())
            isLooking = true
        }
    }
}

// MARK: - The pictures

extension ReceiptCameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = CACurrentMediaTime()
        guard isLooking, time - lastLook > 0.12, let picture = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastLook = time

        let corners = paper(in: picture)
        let device = Self.device
        let look = ReceiptGuide.Look(corners: corners, light: corners.flatMap { light(in: picture, corners: $0) },
                                     isFocused: device?.isAdjustingFocus != true)
        let shouldTake = guide.look(look, at: time)
        if shouldTake {
            isLooking = false
            photo.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
        let seen = Seen(direction: guide.direction, corners: corners,
                        size: CGSize(width: CVPixelBufferGetWidth(picture), height: CVPixelBufferGetHeight(picture)))
        DispatchQueue.main.async { [self] in onLook?(seen) }
    }

    private func paper(in picture: CVPixelBuffer) -> [CGPoint]? {
        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cvPixelBuffer: picture, orientation: .up).perform([request])
        guard let paper = request.results?.first, paper.confidence > 0.8,
              paper.boundingBox.width * paper.boundingBox.height > 0.02 else { return nil }
        // Vision counts from the bottom; the screen from the top.
        return [paper.topLeft, paper.topRight, paper.bottomRight, paper.bottomLeft].map { CGPoint(x: $0.x, y: 1 - $0.y) }
    }

    private func light(in picture: CVPixelBuffer, corners: [CGPoint]) -> ReceiptPhotoTip? {
        // The camera brightens a dark room until it can't any more: then the photo is only noise.
        if let device = Self.device, device.torchMode == .off, device.iso >= device.activeFormat.maxISO * 0.95 { return .dark }
        CVPixelBufferLockBaseAddress(picture, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        // The first plane is the brightness, one byte for each point.
        guard let base = CVPixelBufferGetBaseAddressOfPlane(picture, 0) else { return nil }
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        let width = CVPixelBufferGetWidthOfPlane(picture, 0), height = CVPixelBufferGetHeightOfPlane(picture, 0)
        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(picture, 0)
        return ReceiptPhotoTip.light(ReceiptGuide.squares(corners: corners) { x, y in
            let column = min(max(Int(x * Double(width)), 0), width - 1), row = min(max(Int(y * Double(height)), 0), height - 1)
            return Double(bytes[row * bytesPerRow + column]) / 255
        })
    }
}

extension ReceiptCameraEngine: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image = photo.fileDataRepresentation().flatMap { UIImage(data: $0) }
        DispatchQueue.main.async { [self] in onPhoto?(image) }
    }
}
