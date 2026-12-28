// PaymentMethodIcon.swift
// The one place that decides which picture a payment method has.
//
// Every one is a solid tile with a white mark. BenefitPay's is its real logo
// ("payment-benefitPay" in Assets.xcassets); the others are drawn here, to match it.
// To give another one a logo, add an image named "payment-bankTransfer", "payment-cash"…

import SwiftUI

extension JamiyaPayment.Method {
    /// The same method in the payment history, which also has the icon (`symbol`).
    var record: PaymentRecord.Method {
        switch self {
        case .benefitPay: .benefitPay
        case .bankTransfer: .bankTransfer
        case .cash: .cash
        }
    }
}

struct PaymentMethodIcon: View {
    enum Style {
        /// Beside a name or a row.
        case tile
        /// The same tile, small, inside a line of text.
        case inline
    }

    let method: PaymentRecord.Method
    var style: Style = .tile

    @ScaledMetric(relativeTo: .caption) private var inlineSize = 15.0

    private var size: CGFloat { style == .tile ? 32 : inlineSize }

    /// The method's own logo, in its own colours. It brings its own rounded square.
    private var logo: Image? {
        let asset = "payment-\(method.rawValue)"
        return UIImage(named: asset) != nil ? Image(asset).renderingMode(.original) : nil
    }

    private var color: Color {
        switch method {
        // The same green in dark mode: `success` is too bright there for a white mark.
        case .cash: Color(lightHex: 0x1F7A52, darkHex: 0x1F7A52)
        default: Color.benah.info
        }
    }

    var body: some View {
        Group {
            if let logo {
                logo.resizable().scaledToFit()
            } else {
                Image(systemName: method.symbol).resizable().scaledToFit()
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                    .frame(width: size * 0.62, height: size * 0.62)
                    .frame(width: size, height: size)
                    .background(color, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true) // the name is always beside it, or said by the row
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 12) {
        ForEach(JamiyaPayment.Method.allCases, id: \.self) { method in
            HStack {
                PaymentMethodIcon(method: method.record)
                Text(method.title)
                PaymentMethodIcon(method: method.record, style: .inline)
            }
        }
    }
    .padding()
}
