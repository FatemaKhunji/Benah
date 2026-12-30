// PINPadView.swift
// A keypad with dots for typing a PIN (4 or 6 digits). Used to set a PIN and to unlock.
//
// 📘 Learning note: a view that only shows and reports
// It doesn't know what the PIN is for. It fills the dots, and when the last digit is typed
// it calls `onComplete` with the digits. The screen that uses it decides what happens next.

import SwiftUI

struct PINPadView: View {
    let length: Int
    /// Shown above the dots, e.g. "Enter your PIN".
    let title: String
    var message: String? = nil
    var isError = false
    /// White text, for the navy lock screen.
    var onNavy = false
    let onComplete: (String) -> Void

    @State private var digits = ""
    /// The last digit was typed and the PIN is being handed over: keys wait a moment.
    @State private var finishing = false

    private var textColor: Color { onNavy ? Color.benah.textOnBrand : Color.benah.textPrimary }
    
    private var messageColor: Color {
        if isError { return onNavy ? Color(red: 1, green: 0.6, blue: 0.6) : Color.benah.danger }
        return textColor.opacity(0.8)
    }

    var body: some View {
        VStack(spacing: Space.s24) {
            VStack(spacing: Space.s8) {
                Text(title)
                    .benahFont(.title3)
                    .foregroundStyle(textColor)
                if let message {
                    Text(message)
                        .benahFont(.caption)
                        .foregroundStyle(messageColor)
                }
            }
            HStack(spacing: Space.s16) {
                ForEach(0..<length, id: \.self) { index in
                    Circle()
                        .fill(index < digits.count ? textColor : Color.clear)
                        .overlay(Circle().stroke(textColor, lineWidth: 1.5))
                        .frame(width: 14, height: 14)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(digits.count) of \(length) digits typed")

            VStack(spacing: Space.s12) {
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]], id: \.self) { row in
                    HStack(spacing: Space.s20) {
                        ForEach(row, id: \.self) { key($0) }
                    }
                }
                HStack(spacing: Space.s20) {
                    Color.clear.frame(width: 72, height: 72)
                    key("0")
                    Button {
                        if !finishing, !digits.isEmpty { digits.removeLast() }
                    } label: {
                        Image(systemName: "delete.left")
                            .font(.title3)
                            .foregroundStyle(textColor)
                            .frame(width: 72, height: 72)
                    }
                    .accessibilityLabel("Delete")
                }
            }
        }
    }

    private func key(_ digit: String) -> some View {
        Button { tap(digit) } label: {
            Text(digit)
                .font(.title.weight(.medium))
                .foregroundStyle(textColor)
                .frame(width: 72, height: 72)
                .background(textColor.opacity(0.1), in: Circle())
        }
    }

    /// The last dot fills first, so you see all the dots coloured, then the PIN is checked.
    private func tap(_ digit: String) {
        guard !finishing, digits.count < length else { return }
        digits += digit
        if digits.count == length {
            let entered = digits
            finishing = true
            Task {
                try? await Task.sleep(for: .milliseconds(180))
                onComplete(entered)
                digits = ""
                finishing = false
            }
        }
    }
}

#Preview {
    PINPadView(length: 6, title: "Enter your PIN") { _ in }
}
