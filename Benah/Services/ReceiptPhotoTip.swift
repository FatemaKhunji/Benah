// ReceiptPhotoTip.swift
// One short tip when a receipt photo can't be read well: what got in the way, and what to try.
//
// 📘 Learning note: finding a shadow
// The photo is shrunk to a small grid of grey squares. Paper is bright, so when many squares
// are much darker than the brightest ones, a shadow lies on the receipt. Print hardly
// matters: in a square it is mixed with the paper around it.
//
// The tip is only for scans that went wrong. A receipt that adds up is never commented on,
// however dark the photo.

import Foundation

enum ReceiptPhotoTip: Equatable {
    case shadow, dark, unclear

    var title: String {
        switch self {
        case .shadow: return "A shadow is hiding part of it"
        case .dark: return "It's a little dark in there"
        case .unclear: return "Couldn't quite read that one"
        }
    }

    var advice: String {
        switch self {
        case .shadow: return "Turn a little so the light falls on the receipt, then scan again."
        case .dark: return "Move somewhere brighter or use the flash, then scan again."
        case .unclear: return "Lay it flat with the whole receipt in the photo, then scan again."
        }
    }

    /// The second time, nobody wants the same advice again.
    static func wayOut(hasItems: Bool) -> String {
        hasItems ? "No luck? Just fix the lines below and carry on." : "No luck? Just type the total above and carry on."
    }

    /// The size of the grid.
    static let columns = 16, rows = 32

    /// What is wrong with the light, from the brightness of each square (0 black … 1 white).
    /// Measured on real photos: readable ones have up to 22% dark squares (most under 5%), one with
    /// its prices in a shadow 45%.
    static func light(_ squares: [Double]) -> ReceiptPhotoTip? {
        guard !squares.isEmpty else { return nil }
        let paper = squares.sorted()[squares.count * 9 / 10]
        if paper < 0.35 { return .dark }
        let dark = squares.filter { $0 < paper * 0.45 }.count
        return dark * 4 > squares.count ? .shadow : nil
    }

    /// The tip to show after a scan, if any.
    static func tip(for receipt: ParsedReceipt, light: ReceiptPhotoTip?) -> ReceiptPhotoTip? {
        if receipt.addsUp { return nil }
        let foundNothing = receipt.items.isEmpty && (receipt.total ?? .zero) == .zero
        return light ?? (foundNothing ? .unclear : nil)
    }
}
