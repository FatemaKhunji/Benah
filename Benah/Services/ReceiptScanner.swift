// ReceiptScanner.swift
// Tasks R1–R2: reads the text on a receipt photo with Apple Vision, on the phone (nothing
// is uploaded). Returns one string per printed row, for ReceiptParser.
// (ReceiptRows puts the text back into rows.)

import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision

enum ReceiptScanner {
    struct Failure: LocalizedError {
        var errorDescription: String? { "Couldn't read this photo. Try again in good light, with the whole receipt in view." }
    }

    /// The text rows of every page, top to bottom.
    static func rows(in images: [UIImage]) async throws -> [String] {
        var all: [String] = []
        for image in images {
            all += try await Self.rows(in: image)
        }
        return all
    }

    private static func rows(in image: UIImage) async throws -> [String] {
        guard let original = image.cgImage else { throw Failure() }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        // Vision is slow on big photos: run it away from the main thread.
        return try await Task.detached(priority: .userInitiated) {
            // A photo may show the table and other receipts too: keep only the receipt.
            let (cgImage, direction) = cropped(original, orientation)
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            // Prices and dish names aren't dictionary words: don't "correct" them.
            request.usesLanguageCorrection = false
            let wanted = ["en-US", "ar-SA"]
            let supported = (try? request.supportedRecognitionLanguages()) ?? ["en-US"]
            request.recognitionLanguages = wanted.filter(supported.contains)
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: direction)
            try handler.perform([request])
            let blocks = (request.results ?? []).compactMap { observation -> ReceiptRows.Block? in
                guard let text = observation.topCandidates(1).first?.string else { return nil }
                return ReceiptRows.Block(text: text, box: observation.boundingBox)
            }
            let rows = ReceiptRows.group(blocks)
            #if DEBUG
            // Shown in Xcode's console, to see why a receipt was read wrongly.
            print("Receipt rows:\n" + rows.joined(separator: "\n"))
            #endif
            return rows
        }.value
    }

    /// The receipt cut out of the photo and straightened, or the photo as it was when no
    /// paper is clearly found.
    private nonisolated static func cropped(_ image: CGImage, _ orientation: CGImagePropertyOrientation)
        -> (CGImage, CGImagePropertyOrientation) {
        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        guard let paper = request.results?.first, paper.confidence > 0.8,
              paper.boundingBox.width * paper.boundingBox.height > 0.15 else { return (image, orientation) }
        let upright = CIImage(cgImage: image).oriented(orientation)
        let size = upright.extent.size
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = upright
        filter.topLeft = point(paper.topLeft)
        filter.topRight = point(paper.topRight)
        filter.bottomLeft = point(paper.bottomLeft)
        filter.bottomRight = point(paper.bottomRight)
        guard let output = filter.outputImage,
              let result = CIContext().createCGImage(output, from: output.extent) else { return (image, orientation) }
        return (result, .up)
    }
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
