// MoneyField.swift
// Every number typed in Qattah uses these, so they all behave the same:
//   • MoneyKeypadField: the text field itself. It opens our number keypad, fixed to the
//                       bottom of the screen with "Done" above it, on iPhone and iPad (the
//                       iPad's own number pad floats). Letters can't get in, not even pasted
//                       or typed on a connected keyboard.
//   • BenahMoneyField:  the same with a label, "BHD" and a box, like BenahTextField.
//
// 📘 Learning note
// SwiftUI's TextField can't change its keyboard, so this wraps UIKit's UITextField.
// `inputView` is the view shown instead of the keyboard.

import SwiftUI
import UIKit

struct BenahMoneyField: View {
    let label: String
    @Binding var text: String

    @State private var isFocused = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .benahFont(.labelM)
                .foregroundStyle(Color.benah.textSecondary)
                .accessibilityHidden(true) // the field says it
            HStack(spacing: 10) {
                Text("BHD")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityHidden(true)
                Rectangle()
                    .fill(Color.benah.borderDefault)
                    .frame(width: 1, height: 24)
                MoneyKeypadField(label: label, text: $text, style: .bodyL) { isFocused = $0 }
            }
            .padding(.horizontal, Space.s16)
            .frame(height: 52)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(isFocused ? Color.benah.brandNavy : Color.benah.borderStrong,
                                  lineWidth: isFocused ? 2 : 1)
            }
            .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
}

struct MoneyKeypadField: UIViewRepresentable {
    enum Content { case money, phone }

    /// Read by VoiceOver.
    let label: String
    @Binding var text: String
    /// A phone number has no dot.
    var content = Content.money
    var placeholder = "0.000"
    var style: BenahTextStyle = .bodyM
    /// Not .natural: with an Arabic keyboard on the device, that moves the number to the right.
    var alignment: NSTextAlignment = .left
    /// Only as wide as the number (the big amount on the pay page).
    var hugsText = false
    /// The keypad opens as soon as the field is on screen.
    var startsFocused = false
    var onFocusChange: (Bool) -> Void = { _ in }

    func makeUIView(context: Context) -> UITextField {
        let field = FocusingTextField()
        field.startsFocused = startsFocused
        field.delegate = context.coordinator
        let font = UIFont(name: style.fontName, size: style.size) ?? .systemFont(ofSize: style.size)
        field.font = UIFontMetrics.default.scaledFont(for: font)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = UIColor(Color.benah.textPrimary)
        field.tintColor = UIColor(Color.benah.brandNavy) // the cursor
        field.placeholder = placeholder
        field.textAlignment = alignment
        field.autocorrectionType = .no
        field.accessibilityLabel = label
        // Not .decimalPad or .phonePad: for those the iPad also opens its own floating pad, on
        // top of ours, and greys ours out. What's typed is cleaned below, so letters stay out.
        field.keyboardType = .default
        field.spellCheckingType = .no
        // No shortcuts bar above the keypad on iPad.
        field.inputAssistantItem.leadingBarButtonGroups = []
        field.inputAssistantItem.trailingBarButtonGroups = []
        let coordinator = context.coordinator
        field.inputView = MoneyKeypad(hasDot: content == .money) { [weak field, weak coordinator] key in
            guard let field, let coordinator else { return }
            coordinator.press(key, in: field)
        }
        field.setContentHuggingPriority(hugsText ? .required : .defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
        field.accessibilityLabel = label
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView field: UITextField, context: Context) -> CGSize? {
        let natural = field.intrinsicContentSize
        if hugsText { return CGSize(width: natural.width + 4, height: natural.height) }
        guard let width = proposal.width, width.isFinite else { return natural }
        return CGSize(width: width, height: natural.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: MoneyKeypadField

        init(parent: MoneyKeypadField) { self.parent = parent }

        func textFieldDidBeginEditing(_ textField: UITextField) { parent.onFocusChange(true) }
        func textFieldDidEndEditing(_ textField: UITextField) { parent.onFocusChange(false) }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            textField.resignFirstResponder()
            return true
        }

        /// Pasting, or a connected keyboard. (Our own keypad goes through `press`.)
        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange,
                       replacementString string: String) -> Bool {
            replace(range, with: string, in: textField)
            return false // already done, cleaned
        }

        func press(_ key: MoneyKeypad.Key, in field: UITextField) {
            guard key != .done else {
                field.resignFirstResponder()
                return
            }
            let start = field.beginningOfDocument
            guard let selected = field.selectedTextRange else { return }
            var range = NSRange(location: field.offset(from: start, to: selected.start),
                                length: field.offset(from: selected.start, to: selected.end))
            switch key {
            case .digit(let digit):
                replace(range, with: String(digit), in: field)
            case .dot:
                replace(range, with: ".", in: field)
            case .delete:
                if range.length == 0 {
                    guard range.location > 0 else { return }
                    range = NSRange(location: range.location - 1, length: 1)
                }
                replace(range, with: "", in: field)
            case .done:
                break
            }
        }

        private func replace(_ range: NSRange, with new: String, in field: UITextField) {
            let old = field.text ?? ""
            let typed = (old as NSString).replacingCharacters(in: range, with: new)
            let text = parent.content == .money ? MoneyTyping.clean(typed) : PhoneTyping.clean(typed)
            guard text != old else { return }
            field.text = text
            // The cursor stays where the typing was.
            let place = text == typed ? range.location + (new as NSString).length : (text as NSString).length
            if let position = field.position(from: field.beginningOfDocument, offset: place) {
                field.selectedTextRange = field.textRange(from: position, to: position)
            }
            field.invalidateIntrinsicContentSize()
            parent.text = text
        }
    }
}

/// Opens its keypad when it first appears, if asked to.
private final class FocusingTextField: UITextField {
    var startsFocused = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard startsFocused, window != nil else { return }
        startsFocused = false
        DispatchQueue.main.async { [weak self] in _ = self?.becomeFirstResponder() }
    }
}

// MARK: - The keypad

/// 1–9, dot, 0 and delete, with "Done" above: the full width of the screen, at the bottom.
final class MoneyKeypad: UIInputView, UIInputViewAudioFeedback {
    enum Key: Equatable { case digit(Int), dot, delete, done }

    private let hasDot: Bool
    private let onPress: (Key) -> Void

    /// The usual key click (when the phone's keyboard clicks are on).
    var enableInputClicksWhenVisible: Bool { true }

    init(hasDot: Bool, onPress: @escaping (Key) -> Void) {
        self.hasDot = hasDot
        self.onPress = onPress
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 300), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        translatesAutoresizingMaskIntoConstraints = false
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used from a storyboard") }

    private func build() {
        let done = button(.done, title: "Done")
        let bar = UIView()
        bar.backgroundColor = UIColor(Color.benah.bgSurface)
        done.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(done)

        let rows: [[UIView]] = [
            [digit(1, ""), digit(2, "ABC"), digit(3, "DEF")],
            [digit(4, "GHI"), digit(5, "JKL"), digit(6, "MNO")],
            [digit(7, "PQRS"), digit(8, "TUV"), digit(9, "WXYZ")],
            [hasDot ? button(.dot, title: ".") : UIView(), digit(0, ""), button(.delete, symbol: "delete.left")],
        ]
        let keys = UIStackView(arrangedSubviews: rows.map { row in
            let line = UIStackView(arrangedSubviews: row)
            line.distribution = .fillEqually
            line.spacing = 6
            return line
        })
        keys.axis = .vertical
        keys.distribution = .fillEqually
        keys.spacing = 7

        for view in [bar, keys] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        // Number pads read left to right in every language.
        semanticContentAttribute = .forceLeftToRight
        let bottom = keys.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -8)
        bottom.priority = .init(999)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: topAnchor),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 48),
            done.trailingAnchor.constraint(equalTo: bar.safeAreaLayoutGuide.trailingAnchor, constant: -8),
            done.topAnchor.constraint(equalTo: bar.topAnchor),
            done.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            keys.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 8),
            keys.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 6),
            keys.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -6),
            keys.heightAnchor.constraint(equalToConstant: 4 * 47 + 3 * 7),
            bottom,
        ])
    }

    private func digit(_ number: Int, _ letters: String) -> UIButton {
        button(.digit(number), title: "\(number)", letters: letters)
    }

    private func button(_ key: Key, title: String? = nil, letters: String = "", symbol: String? = nil) -> UIButton {
        var look = UIButton.Configuration.plain()
        look.contentInsets = .zero
        look.titleAlignment = .center
        look.titlePadding = 0
        look.baseForegroundColor = UIColor(key == .done ? Color.benah.brandNavy : Color.benah.textPrimary)
        if let title {
            let font = key == .done ? UIFont(name: BenahTextStyle.button.fontName, size: 17) ?? .boldSystemFont(ofSize: 17)
                                    : UIFont.systemFont(ofSize: 25)
            look.attributedTitle = AttributedString(title, attributes: AttributeContainer([.font: font]))
        }
        if !letters.isEmpty {
            look.attributedSubtitle = AttributedString(letters, attributes: AttributeContainer([
                .font: UIFont.systemFont(ofSize: 10, weight: .bold), .kern: CGFloat(2),
            ]))
        }
        if let symbol {
            look.image = UIImage(systemName: symbol,
                                 withConfiguration: UIImage.SymbolConfiguration(pointSize: 21, weight: .regular))
        }
        if key == .done { look.contentInsets = .init(top: 0, leading: 16, bottom: 0, trailing: 16) }

        let button = UIButton(configuration: look, primaryAction: UIAction { [weak self] _ in
            UIDevice.current.playInputClick()
            self?.onPress(key)
        })
        if case .digit = key {
            // White keys that turn grey while pressed, like the phone's own.
            button.configurationUpdateHandler = { button in
                button.configuration?.background.backgroundColor =
                    UIColor(button.isHighlighted ? Color.benah.bgSunken : Color.benah.bgSurface)
                button.configuration?.background.cornerRadius = 6
            }
        }
        switch key {
        case .dot: button.accessibilityLabel = "Decimal point"
        case .delete: button.accessibilityLabel = "Delete"
        case .digit(let number): button.accessibilityLabel = "\(number)" // not "2 ABC"
        case .done: break
        }
        return button
    }
}
