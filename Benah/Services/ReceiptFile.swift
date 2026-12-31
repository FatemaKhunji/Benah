// ReceiptFile.swift
// Task R1: a receipt from the Files app, a picture or a PDF, as pictures for ReceiptScanner.

import PDFKit
import UIKit
import UniformTypeIdentifiers

enum ReceiptFile {
    static let types: [UTType] = [.image, .pdf]
    /// More pages than this isn't a receipt.
    private static let mostPages = 10

    struct Pages {
        var images: [UIImage]
        /// A photo may show the table too. A PDF is only the receipt.
        var isPhoto: Bool
    }

    /// nil when the file can't be opened (damaged, or a PDF with a password).
    static func pages(at url: URL) async -> Pages? {
        // Big files take a moment: not on the main thread.
        await Task.detached(priority: .userInitiated) { () -> Pages? in
            // Files outside the app may only be read between these two calls.
            let opened = url.startAccessingSecurityScopedResource()
            defer { if opened { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { return nil }
            if let image = UIImage(data: data) { return Pages(images: [image], isPhoto: true) }
            guard let pdf = PDFDocument(data: data), !pdf.isLocked else { return nil }
            let images = (0..<min(pdf.pageCount, mostPages)).compactMap { pdf.page(at: $0) }.map(picture)
            return images.isEmpty ? nil : Pages(images: images, isPhoto: false)
        }.value
    }

    /// Large enough to read small print, on white (a PDF page has no background).
    private nonisolated static func picture(of page: PDFPage) -> UIImage {
        let size = page.bounds(for: .mediaBox).size
        let scale = min(3, 4000 / max(size.width, size.height, 1))
        return page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .mediaBox)
    }
}
