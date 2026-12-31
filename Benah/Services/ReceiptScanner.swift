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

    struct Scan {
        var rows: [String] = []
        /// What is wrong with the light on the photo, for a tip if the receipt wasn't read well.
        var light: ReceiptPhotoTip?
    }

    /// The text rows of every page, top to bottom. A photo from the library is cut down to
    /// the receipt first; pages from the document camera already are.
    static func scan(_ images: [UIImage], cropToPaper: Bool) async throws -> Scan {
        var all = Scan()
        for image in images {
            let page = try await Self.scan(image, cropToPaper: cropToPaper)
            all.rows += page.rows
            all.light = all.light ?? page.light
        }
        return all
    }

    private static func scan(_ image: UIImage, cropToPaper: Bool) async throws -> Scan {
        guard let original = image.cgImage else { throw Failure() }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        // Vision is slow on big photos: run it away from the main thread.
        return try await Task.detached(priority: .userInitiated) {
            // A photo may show the table and other receipts too: the receipt is cut out first.
            // One way of reading rarely suits every receipt, so a few are tried until the
            // lines add up to the printed total. If none does, the best one is kept.
            let paper = cropToPaper ? cropped(original, orientation) : nil
            let whole = Photo(image: original, orientation: orientation)
            let photos = [paper.map { Photo(image: $0, orientation: .up) }, whole].compactMap { $0 }
            var best: (rows: [String], score: Int)?
            for (name, languages, photo) in attempts(photos) {
                let rows = try read(photo.image, photo.orientation, languages: languages)
                let receipt = ReceiptParser.parse(rows)
                log(rows, name, addsUp: receipt.addsUp)
                let score = ReceiptParser.score(receipt)
                if best == nil || score > best!.score { best = (rows, score) }
                if receipt.addsUp { break }
            }
            // Without the edges of the paper, a dark table would look like a shadow.
            var light = ReceiptPhotoTip.light(brightness(of: paper ?? original))
            if cropToPaper, paper == nil, light == .shadow { light = nil }
            return Scan(rows: best?.rows ?? [], light: light)
        }.value
    }

    /// The photo as a small grid of grey squares, 0 (black) to 1 (white).
    private nonisolated static func brightness(of image: CGImage) -> [Double] {
        let width = ReceiptPhotoTip.columns, height = ReceiptPhotoTip.rows
        var squares = [UInt8](repeating: 0, count: width * height)
        let isDrawn = squares.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return isDrawn ? squares.map { Double($0) / 255 } : []
    }

    /// The reference number on a payment screenshot, or in the name of the file it came from.
    /// Read with English first, Arabic labels often come out as nonsense ("gallü" for "رقم المرجع").
    /// So when that finds nothing, it's read once more with Arabic first. The page comes before the file name.
    static func reference(in image: UIImage, fileName: String? = nil) async -> String? {
        let first = (try? await privateRows(in: image)) ?? []
        if let found = ReferenceFinder.reference(in: first, withoutLabel: false) { return found }
        guard !Task.isCancelled else { return nil }
        let second = (try? await privateRows(in: image, arabicFirst: true)) ?? []
        return ReferenceFinder.reference(in: second) ?? fileName.flatMap(ReferenceFinder.reference(inFileName:))
    }

    /// The rows of a payment screenshot, for ReferenceFinder. Never logged: they show payment details.
    static func privateRows(in image: UIImage, arabicFirst: Bool = false) async throws -> [String] {
        guard let picture = image.cgImage else { throw Failure() }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return try await Task.detached(priority: .userInitiated) {
            try read(picture, orientation, languages: arabicFirst ? ["ar-SA", "en-US"] : ["en-US", "ar-SA"]).filter { !$0.isEmpty }
        }.value
    }

    private struct Photo { let image: CGImage; let orientation: CGImagePropertyOrientation }

    /// The ways to read a photo, the most likely one first. Vision reads best the language
    /// it is given first. The last one helps with dark photos and faded print.
    private nonisolated static func attempts(_ photos: [Photo]) -> [(String, [String], Photo)] {
        let english = ["en-US", "ar-SA"], arabic = ["ar-SA", "en-US"]
        var list = photos.map { ("English first", english, $0) } + photos.map { ("Arabic first", arabic, $0) }
        if let photo = photos.first, let clear = clearer(photo) {
            list += [("clearer, English first", english, clear), ("clearer, Arabic first", arabic, clear)]
        }
        return list
    }

    /// Grey, brighter and with more contrast.
    private nonisolated static func clearer(_ photo: Photo) -> Photo? {
        let filter = CIFilter.documentEnhancer()
        filter.inputImage = CIImage(cgImage: photo.image)
        filter.amount = 1
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
            .map { Photo(image: $0, orientation: photo.orientation) }
    }

    private nonisolated static func read(_ image: CGImage, _ orientation: CGImagePropertyOrientation,
                                         languages: [String]) throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Prices and dish names aren't dictionary words: don't "correct" them.
        request.usesLanguageCorrection = false
        let supported = (try? request.supportedRecognitionLanguages()) ?? ["en-US"]
        request.recognitionLanguages = languages.filter(supported.contains)
        try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        let blocks = (request.results ?? []).compactMap { found -> ReceiptRows.Block? in
            guard let text = found.topCandidates(1).first?.string else { return nil }
            // The four corners follow tilted text; the box around them would be too high.
            let left = (found.topLeft.y + found.bottomLeft.y) / 2, right = (found.topRight.y + found.bottomRight.y) / 2
            let width = found.topRight.x - found.topLeft.x
            guard width > 0 else { return ReceiptRows.Block(text: text, box: found.boundingBox) }
            let height = max(found.topLeft.y - found.bottomLeft.y, 0.001)
            let box = CGRect(x: found.boundingBox.minX, y: (left + right - height) / 2,
                             width: found.boundingBox.width, height: height)
            return ReceiptRows.Block(text: text, box: box, slope: (right - left) / width)
        }
        return ReceiptRows.groupWithGaps(blocks)
    }

    private nonisolated static func log(_ rows: [String], _ source: String, addsUp: Bool) {
        #if DEBUG
        // Shown in Xcode's console, to see why a receipt was read wrongly.
        print("Receipt rows (\(source), \(addsUp ? "adds up" : "doesn't add up")):\n" + rows.joined(separator: "\n"))
        #endif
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
