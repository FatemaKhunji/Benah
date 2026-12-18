// ReceiptScanner.swift
// Tasks R1–R2: reads the text on a receipt photo with Apple Vision, on the phone (nothing
// is uploaded). Returns one string per printed row, for ReceiptParser.
//
// 📘 Learning note: why rows have to be rebuilt
// Vision finds blocks of text and where they are on the photo. On a receipt the item name
// and its price are often far apart, so Vision returns them as two blocks. Blocks whose
// middle is at about the same height are put back together, left to right, into one row.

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
            let blocks = (request.results ?? []).compactMap { observation -> Block? in
                guard let text = observation.topCandidates(1).first?.string else { return nil }
                return Block(text: text, box: observation.boundingBox)
            }
            return group(blocks)
        }.value
    }

    /// One piece of text and where it is (Vision's box: 0…1, origin at the bottom left).
    struct Block {
        let text: String
        let box: CGRect
    }

    /// Puts blocks at the same height into one row, left to right; rows top to bottom.
    static func group(_ blocks: [Block]) -> [String] {
        let sorted = blocks.sorted { $0.box.midY > $1.box.midY }
        var rows: [[Block]] = []
        for block in sorted {
            if let last = rows.last?.last,
               abs(last.box.midY - block.box.midY) < max(last.box.height, block.box.height) * 0.6 {
                rows[rows.count - 1].append(block)
            } else {
                rows.append([block])
            }
        }
        return rows.map { row in
            row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "  ")
        }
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
