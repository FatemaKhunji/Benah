// ReceiptCameraViewModel.swift
// Task R1: the receipt camera. It points, says what to change, takes the photo when all is
// right and reads it straight away, so a bad photo never leaves the camera.

import AVFoundation
import Observation
import UIKit

@Observable
@MainActor
final class ReceiptCameraViewModel {
    enum Stage: Equatable {
        case looking, reading
        /// Read, but the lines don't add up: a misread price, or there is more of the receipt.
        case review
        case noPermission
    }

    private(set) var stage = Stage.looking
    private(set) var direction = ReceiptGuide.Direction.findReceipt
    private(set) var corners: [CGPoint]?
    private(set) var pictureSize = CGSize.zero
    private(set) var isLightOn = false
    /// The rows of the receipt, when it's done.
    private(set) var finished: [String]?

    let engine = ReceiptCameraEngine()
    var hasLight: Bool { ReceiptCameraEngine.device?.hasTorch == true }

    /// The parts already read of a long receipt.
    private var earlierRows: [String] = []
    private var rows: [String] = []
    private var reading: Task<Void, Never>?

    var message: String {
        stage == .reading ? "Got it! Reading…" : direction.text
    }

    func start() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            stage = .noPermission
            return
        }
        guard !Task.isCancelled else { return } // closed while the question was open
        engine.onLook = { [weak self] seen in MainActor.assumeIsolated { self?.show(seen) } }
        engine.onPhoto = { [weak self] image in MainActor.assumeIsolated { self?.read(image) } }
        engine.start()
    }

    func stop() {
        reading?.cancel()
        engine.stop()
    }

    func toggleLight() {
        isLightOn.toggle()
        engine.setLight(isLightOn)
    }

    private func show(_ seen: ReceiptCameraEngine.Seen) {
        guard stage == .looking else { return }
        if direction != seen.direction {
            direction = seen.direction
            UIAccessibility.post(notification: .announcement, argument: direction.text)
        }
        corners = seen.corners
        pictureSize = seen.size
    }

    private func read(_ image: UIImage?) {
        stage = .reading
        reading = Task {
            var scan: ReceiptScanner.Scan?
            if let image { scan = try? await ReceiptScanner.scan([image], cropToPaper: true) }
            guard !Task.isCancelled else { return }
            let all = earlierRows + (scan?.rows ?? [])
            let receipt = ReceiptParser.parse(all)
            if receipt.addsUp {
                rows = all
                use()
            } else if let tip = ReceiptPhotoTip.tip(for: ReceiptParser.parse(scan?.rows ?? []), light: scan?.light) {
                lookAgain(tip) // the photo isn't good enough: say why and go on looking
            } else {
                rows = all
                stage = .review
            }
        }
    }

    // MARK: After a photo that doesn't add up

    func use() { finished = rows }

    func takeAgain() { lookAgain(nil) }

    func scanNextPart() {
        earlierRows = rows
        lookAgain(nil, nextPart: true)
    }

    private func lookAgain(_ reason: ReceiptPhotoTip?, nextPart: Bool = false) {
        corners = nil
        stage = .looking
        engine.lookAgain(reason, nextPart: nextPart)
    }
}
