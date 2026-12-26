// ReceiptScanner.swift
// Tasks R1–R2: reads the text on a receipt photo with Apple Vision, on the phone (nothing
// is uploaded). Returns one string per printed row, for ReceiptParser.
// (ReceiptRows puts the text back into rows.)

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
        guard let cgImage = image.cgImage else { throw Failure() }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        // Vision is slow on big photos: run it away from the main thread.
        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            // Prices and dish names aren't dictionary words: don't "correct" them.
            request.usesLanguageCorrection = false
            let wanted = ["en-US", "ar-SA"]
            let supported = (try? request.supportedRecognitionLanguages()) ?? ["en-US"]
            request.recognitionLanguages = wanted.filter(supported.contains)
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation)
            try handler.perform([request])
            let blocks = (request.results ?? []).compactMap { observation -> ReceiptRows.Block? in
                guard let text = observation.topCandidates(1).first?.string else { return nil }
                return ReceiptRows.Block(text: text, box: observation.boundingBox)
            }
            return ReceiptRows.group(blocks)
        }.value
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
