// ReceiptGuide.swift
// Task R1: what the receipt camera says while you point it, and when it takes the photo.
//
// 📘 Learning note: why this file has no camera in it
// The camera (ReceiptCameraEngine) only describes each picture: where the paper is and how the
// light falls. All decisions are made here, from those few numbers, so they can be tested
// without a phone.
//
// One direction at a time, the most useful first, and never flickering: a new one is shown
// only when it is still true a moment later.

import Foundation

struct ReceiptGuide {
    enum Direction: Equatable {
        case findReceipt, moveBack, moveCloser, dark, shadow, holdStill, ready
        /// The photo was taken, but its text couldn't be read.
        case layFlat

        var text: String {
            switch self {
            case .findReceipt: return "Point at the receipt"
            case .moveBack: return "Move back a little so it all fits"
            case .moveCloser: return "Come a bit closer"
            case .dark: return "Too dark. Try the light, or a brighter spot"
            case .shadow: return "There's a shadow on it. Turn a little"
            case .holdStill: return "Hold still…"
            case .ready: return "Perfect, stay there…"
            case .layFlat: return "Couldn't read that one. Lay it flat and we'll try again"
            }
        }
    }

    /// One picture from the camera.
    struct Look {
        /// The paper: top left, top right, bottom right, bottom left (0…1 from the top left). nil when none is seen.
        var corners: [CGPoint]?
        var light: ReceiptPhotoTip?
        var isFocused = true
    }

    /// A direction must last this long before it replaces the one on screen.
    static let settling = 0.4
    /// Everything must be right for this long before the photo is taken.
    static let steady = 0.8
    /// After a photo that couldn't be read, the reason stays on screen this long.
    static let explaining = 2.5

    private(set) var direction = Direction.findReceipt
    /// The next part of a long receipt runs off the picture, and that's fine.
    var allowsCutOff = false

    private var next = Direction.findReceipt
    private var nextSince = 0.0
    private var lastCorners: [CGPoint]?
    private var explainingUntil = 0.0

    /// Updates `direction`. True when the photo should be taken now.
    mutating func look(_ look: Look, at time: Double) -> Bool {
        let found = judge(look)
        lastCorners = look.corners
        if found != next {
            next = found
            nextSince = time
        }
        guard time >= explainingUntil else {
            nextSince = time
            return false
        }
        let lasted = time - nextSince
        if found == .ready || lasted >= Self.settling { direction = found }
        return found == .ready && lasted >= Self.steady
    }

    /// Starts again after a photo that wasn't good enough, saying why.
    mutating func startAgain(_ reason: ReceiptPhotoTip?, at time: Double) {
        next = .findReceipt
        nextSince = time
        lastCorners = nil
        guard let reason else {
            direction = .findReceipt
            explainingUntil = time
            return
        }
        switch reason {
        case .shadow: direction = .shadow
        case .dark: direction = .dark
        case .unclear: direction = .layFlat
        }
        explainingUntil = time + Self.explaining
    }

    private func judge(_ look: Look) -> Direction {
        guard let corners = look.corners, corners.count == 4 else { return .findReceipt }
        let xs = corners.map { Double($0.x) }, ys = corners.map { Double($0.y) }
        let edge = 0.012
        if !allowsCutOff, (xs + ys).contains(where: { $0 < edge || $0 > 1 - edge }) { return .moveBack }
        // A receipt is long and narrow, so only its longer side has to fill the picture.
        if max(xs.max()! - xs.min()!, ys.max()! - ys.min()!) < 0.5 { return .moveCloser }
        if look.light == .dark { return .dark }
        if look.light == .shadow { return .shadow }
        guard look.isFocused, let lastCorners, lastCorners.count == 4 else { return .holdStill }
        let moved = zip(corners, lastCorners).map { max(abs($0.x - $1.x), abs($0.y - $1.y)) }.max() ?? 1
        return moved < 0.015 ? .ready : .holdStill
    }

    /// The brightness of the paper as the grid that `ReceiptPhotoTip.light` looks at. `value` is the
    /// brightness (0…1) at a place in the picture; each square is the middle of a few of them.
    static func squares(corners: [CGPoint], value: (Double, Double) -> Double) -> [Double] {
        guard corners.count == 4 else { return [] }
        let columns = ReceiptPhotoTip.columns, rows = ReceiptPhotoTip.rows, steps = 3
        func place(_ u: Double, _ v: Double) -> (Double, Double) {
            func mix(_ path: KeyPath<CGPoint, CGFloat>) -> Double {
                let c = corners.map { Double($0[keyPath: path]) }
                return (c[0] * (1 - u) + c[1] * u) * (1 - v) + (c[3] * (1 - u) + c[2] * u) * v
            }
            return (mix(\.x), mix(\.y))
        }
        var squares: [Double] = []
        for row in 0..<rows {
            for column in 0..<columns {
                var sum = 0.0
                for i in 0..<(steps * steps) {
                    let u = (Double(column) + (Double(i % steps) + 0.5) / Double(steps)) / Double(columns)
                    let v = (Double(row) + (Double(i / steps) + 0.5) / Double(steps)) / Double(rows)
                    let (x, y) = place(u, v)
                    sum += value(x, y)
                }
                squares.append(sum / Double(steps * steps))
            }
        }
        return squares
    }
}
