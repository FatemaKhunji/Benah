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

    /// The text rows of every page, top to bottom. A photo from the library is cut down to
    /// the receipt first; pages from the document camera already are.
    static func rows(in images: [UIImage], cropToPaper: Bool) async throws -> [String] {
        var all: [String] = []
        for image in images {
            all += try await Self.rows(in: image, cropToPaper: cropToPaper)
        }
        return all
    }

    private static func rows(in image: UIImage, cropToPaper: Bool) async throws -> [String] {
        guard let original = image.cgImage else { throw Failure() }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        // Vision is slow on big photos: run it away from the main thread.
        return try await Task.detached(priority: .userInitiated) {
            // A photo may show the table and other receipts too: keep only the receipt.
            if cropToPaper, let paper = cropped(original, orientation) {
                let rows = try read(paper, .up)
                // A wrong crop must not lose the receipt: then the whole photo is read.
                if !ReceiptParser.parse(rows).items.isEmpty { return log(rows, "cropped to the paper") }
            }
            return log(try read(original, orientation), "whole image")
        }.value
    }

    /// The rows of a payment screenshot, for ReferenceFinder. Never logged: they show payment details.
    static func privateRows(in image: UIImage) async throws -> [String] {
        guard let picture = image.cgImage else { throw Failure() }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return try await Task.detached(priority: .utility) { try read(picture, orientation) }.value
    }

    private nonisolated static func read(_ image: CGImage, _ orientation: CGImagePropertyOrientation) throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Prices and dish names aren't dictionary words: don't "correct" them.
        request.usesLanguageCorrection = false
        let wanted = ["en-US", "ar-SA"]
        let supported = (try? request.supportedRecognitionLanguages()) ?? ["en-US"]
        request.recognitionLanguages = wanted.filter(supported.contains)
        try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        let blocks = (request.results ?? []).compactMap { observation -> ReceiptRows.Block? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return ReceiptRows.Block(text: text, box: observation.boundingBox)
        }
        return ReceiptRows.group(blocks)
    }

    private nonisolated static func log(_ rows: [String], _ source: String) -> [String] {
        #if DEBUG
        // Shown in Xcode's console, to see why a receipt was read wrongly.
        print("Receipt rows (\(source)):\n" + rows.joined(separator: "\n"))
        #endif
        return rows
    }

    /// The receipt cut out of the photo and straightened. nil when no paper is clearly found.
    private nonisolated static func cropped(_ image: CGImage, _ orientation: CGImagePropertyOrientation) -> CGImage? {
        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        guard let paper = request.results?.first, paper.confidence > 0.8,
              paper.boundingBox.width * paper.boundingBox.height > 0.15 else { return nil }
        let upright = CIImage(cgImage: image).oriented(orientation)
        let size = upright.extent.size
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = upright
        filter.topLeft = point(paper.topLeft)
        filter.topRight = point(paper.topRight)
        filter.bottomLeft = point(paper.bottomLeft)
        filter.bottomRight = point(paper.bottomRight)
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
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
