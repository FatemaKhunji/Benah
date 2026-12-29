// SimulatedPaySheet.swift
// Task P1 (first part): the review → paying → done screens of a SIMULATED payment.
// No real money moves. The sheet only shows the steps; the caller's `onPay` does the
// saving (e.g. QattahPaymentService). Written to be reused by Jam'iya and Lammah later.
//
// Two ways to open it:
//   • a fixed amount (pay my share):        SimulatedPaySheet(title:, paidTo:, amount: x) { … }
//   • the payer types it (a contribution):  SimulatedPaySheet(title:, paidTo:, amount: nil) { … }

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// The pretend bank said no (the "Simulate a declined payment" switch). Nothing is saved.
private struct SimulatedDecline: LocalizedError {
    var errorDescription: String? { "Your bank declined this payment (simulated). You have not been charged." }
}

struct SimulatedPaySheet: View {
    let title: String
    /// Who receives it, e.g. "Huda · Eid gift".
    let paidTo: String
    /// nil = the payer types the amount.
    let amount: Money?
    /// Shown under the amount field when the payer types it.
    var amountNote: String? = nil
    /// Target collections: what's still missing, to warn when someone gives more than that.
    var stillNeeded: Money? = nil
    /// The host's first name: "Send to Huda", and who can see the screenshot.
    var hostFirstName: String? = nil
    /// Does the saving and returns the receipt (shown on the done screen). Throw to show
    /// the "didn't go through" screen.
    let onPay: @MainActor (Money, PaymentRecord.Method, String?, String?) async throws -> PaymentRecord?

    @Environment(\.dismiss) private var dismiss

    private enum Step: Equatable { case review, paying, done, failed(String) }
    @State private var step: Step = .review
    /// The last method used is chosen again next time (on this phone).
    @AppStorage("recordedPay.lastMethod") private var method: PaymentRecord.Method = .benefitPay
    @State private var reference = ""
    @State private var screenshot: Data?
    @State private var picked: PhotosPickerItem?
    /// Upload: the three ways to add the payment proof.
    @State private var showSource = false
    @State private var showLibrary = false
    @State private var showFiles = false
    @State private var showCamera = false
    /// Like the Jam'iya payment: what the screenshot scan filled in, and whether it found nothing.
    @State private var scannedReference: String?
    @State private var scan: Task<Void, Never>?
    @State private var scanFoundNothing = false
    /// Sending was tapped with something missing: show what.
    @State private var showErrors = false
    @Environment(AppSession.self) private var session
    @State private var showTip = false
    @State private var tipAlert = false
    @State private var amountText = ""
    @FocusState private var amountFocused: Bool
    /// The receipt of the payment that went through.
    @State private var receipt: PaymentRecord?
    /// The amount at the moment Pay was tapped (the caller's amount can change once it's saved).
    @State private var paidAmount: Money = .zero
    /// Test builds only: make the pretend bank say no, to show the failure screen.
    @State private var simulateDecline = false

    /// The most one payment can be, typed or set by the host, so a slip like 9999999
    /// can't go through.
    static let maximum = Qattah.maximum

    private var chosenAmount: Money? { amount ?? Money(text: amountText) }
    private var isOverMaximum: Bool { (chosenAmount ?? .zero) > Self.maximum }
    private var cleanReference: String { reference.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var needsProof: Bool { method != .cash }
    private var canPay: Bool {
        (chosenAmount ?? .zero) > .zero && !isOverMaximum
            && (!needsProof || (!cleanReference.isEmpty && screenshot != nil))
    }

    private func loadScreenshot(_ item: PhotosPickerItem) async {
        defer { picked = nil }
        if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
            use(image)
        }
    }

    /// A file from the Files app (a screenshot saved there, a photo).
    private func loadFile(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        if let data = try? Data(contentsOf: url), let image = UIImage(data: data) { use(image) }
    }

    /// Keeps the picture (made small enough to save) and reads its reference.
    private func use(_ image: UIImage) {
        guard let jpeg = PaymentScreenshot.jpeg(from: image) else { return }
        screenshot = jpeg
        readReference(from: image)
    }

    /// Reads the reference in the background, like the Jam'iya payment. Sending never waits for it,
    /// and what the member typed is never replaced.
    private func readReference(from image: UIImage) {
        forgetScan()
        scan = Task {
            let rows = (try? await ReceiptScanner.privateRows(in: image)) ?? []
            guard !Task.isCancelled else { return }
            guard let found = ReferenceFinder.reference(in: rows) else {
                scanFoundNothing = true
                return
            }
            guard step == .review, cleanReference.isEmpty else { return }
            reference = found
            scannedReference = found
        }
    }

    /// The picture changed or was removed: its reference goes too, unless the member changed it.
    private func forgetScan() {
        scan?.cancel()
        scan = nil
        scanFoundNothing = false
        if let scannedReference, reference == scannedReference { reference = "" }
        scannedReference = nil
    }

    /// Who can see the screenshot (the same sentence as in a Jam'iya payment).
    private var whoSees: String {
        let host = hostFirstName ?? "the host"
        return "Only you and \(host), the host, can see it. Benah's team can too if the payment is reported."
    }

    /// The note under a typed amount: too much, more than needed, or the caller's note.
    private var typedAmountNote: String? {
        if isOverMaximum { return "The most you can pay at once is \(Self.maximum.formatted())." }
        if let stillNeeded, stillNeeded > .zero, let typed = chosenAmount, typed > stillNeeded {
            return "That's more than the \(stillNeeded.formatted()) still needed. You can still give it."
        }
        return amountNote
    }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .review: review
                case .paying: status(icon: nil, title: "Paying…", message: "Please wait a moment.")
                case .done: status(icon: .check, title: "Payment sent",
                                   message: "\(paidAmount.formatted()) to \(paidTo). It counts once they confirm they received it.")
                    .overlay(alignment: .bottom) { receiptCard.padding(.bottom, 120) }
                case .failed(let message): status(icon: .info, title: "Payment didn't go through",
                                                  message: message)
                }
            }
            .benahScreenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step == .review {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                            .accessibilityLabel("Close")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { bottomButton }
        }
        .interactiveDismissDisabled(step == .paying)
        .onDisappear { scan?.cancel() }
        // A small tap on the wrist/phone when it goes through or fails.
        .sensoryFeedback(trigger: step) { _, new in
            switch new {
            case .done: .success
            case .failed: .error
            default: nil
            }
        }
        .presentationDetents([.large])
        .alert("Follow your payments", isPresented: $tipAlert) {
            Button("Got it") { dismiss() }
        } message: {
            Text("Payments appear in Profile → Payment history once they are confirmed.")
        }
    }

    // MARK: Review

    private var review: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                amountCard
                methodsCard
                screenshotField
                // Cash: only the photo (optional), no reference number.
                if needsProof { referenceField }
            }
            .padding(Space.s20)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        // A typed amount: the cursor is ready in the box.
        .task {
            guard amount == nil else { return }
            try? await Task.sleep(for: .milliseconds(450))
            amountFocused = true
        }
    }

    /// The amount, big, then who gets it (the same look as a Jam'iya payment).
    private var amountCard: some View {
        VStack(spacing: 2) {
            if let amount {
                Text(amount.formatted())
                    .benahFont(.amountXL)
                    .foregroundStyle(Color.benah.textPrimary)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: Space.s8) {
                    Text("BHD")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textSecondary)
                    TextField("0.000", text: $amountText)
                        .benahFont(.amountL)
                        .keyboardType(.decimalPad)
                        .focused($amountFocused)
                        .tint(Color.benah.brandNavy)
                        .fixedSize()
                        .accessibilityLabel("Amount")
                }
                quickAmounts
            }
            Text("to \(paidTo)")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            if amount == nil || isOverMaximum, let note = typedAmountNote {
                Text(note)
                    .benahFont(.caption)
                    .foregroundStyle(isOverMaximum ? Color.benah.danger : Color.benah.textSecondary)
            }
            if showErrors, amount == nil, (chosenAmount ?? .zero) <= .zero {
                Text("Enter an amount")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.danger)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: amount == nil ? .contain : .combine)
    }

    private var methodsCard: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            // The same choice as recording a Jam'iya payment: same cards, same icons.
            Text("How did you pay?")
                .benahFont(.labelM)
                .foregroundStyle(Color.benah.textSecondary)
                .accessibilityAddTraits(.isHeader)
            ForEach([PaymentRecord.Method.benefitPay, .bankTransfer, .cash], id: \.self) { option in
                SelectableCard(isSelected: method == option) { method = option } content: {
                    PaymentMethodIcon(method: option)
                    Text(option.title)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                }
            }
        }
    }

    private var screenshotField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                Text(needsProof ? "Payment proof" : "Payment proof (optional)")
                    .benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
                if needsProof {
                    Text("*").benahFont(.labelM).foregroundStyle(Color.benah.danger).accessibilityHidden(true)
                }
            }
            if let screenshot, let image = UIImage(data: screenshot) {
                HStack(spacing: Space.s12) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 56, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                        .accessibilityLabel("Your payment proof")
                    Button("Change") { showSource = true }
                        .buttonStyle(.benah(.secondary, size: .small, fullWidth: false, hasLargeTapArea: true))
                    Button("Remove") {
                        self.screenshot = nil
                        forgetScan()
                    }
                    .buttonStyle(.benah(.tertiary, size: .small, fullWidth: false, hasLargeTapArea: true))
                }
            } else {
                Button { showSource = true } label: {
                    Label("Upload", systemImage: "arrow.up.circle")
                }
                .buttonStyle(.benah(.secondary))
                if showErrors && needsProof {
                    Text("Upload the payment proof").benahFont(.caption).foregroundStyle(Color.benah.danger)
                }
            }
            Text(whoSees).benahFont(.caption).foregroundStyle(Color.benah.textTertiary)
        }
        // Take a photo, or choose one from Photos or Files.
        .confirmationDialog("Upload payment proof", isPresented: $showSource, titleVisibility: .visible) {
            if ReceiptCamera.isAvailable {
                Button("Take photo") { showCamera = true }
            }
            Button("Choose from photos") { showLibrary = true }
            Button("Choose from files") { showFiles = true }
            Button("Cancel", role: .cancel) {}
        }
        .photosPicker(isPresented: $showLibrary, selection: $picked, matching: .images)
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image], onCompletion: loadFile)
        .fullScreenCover(isPresented: $showCamera) {
            ReceiptCamera { pages in
                showCamera = false
                if let first = pages.first { use(first) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task { await loadScreenshot(item) }
        }
    }

    private var referenceField: some View {
        VStack(alignment: .leading, spacing: 6) {
            BenahTextArea(label: "Reference number",
                          text: $reference, placeholder: "From your payment receipt",
                          isRequired: true,
                          error: showErrors && cleanReference.isEmpty ? "Enter the reference number" : nil,
                          maxLength: 60, showsCounter: false, singleLine: true)
                .autocorrectionDisabled()
            if let scannedReference, reference == scannedReference {
                Text("Read from your payment proof. Check it's right.")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            } else if scanFoundNothing, needsProof, !showErrors, cleanReference.isEmpty {
                Text("Couldn't read it. Type it from your receipt.")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
        }
    }

    /// One tap fills the amount: BHD 5, BHD 10, or what's still needed for a target.
    private var quickAmounts: some View {
        HStack(spacing: Space.s8) {
            quickButton("BHD 5", Money(dinars: 5))
            quickButton("BHD 10", Money(dinars: 10))
            if let stillNeeded, stillNeeded > .zero {
                quickButton("What's left", stillNeeded)
            }
        }
    }

    private func quickButton(_ title: String, _ value: Money) -> some View {
        Button(title) { amountText = value.plainText }
            .benahFont(.labelM)
            .padding(.horizontal, Space.s12)
            .padding(.vertical, 6)
            .background(Color.benah.bgSurface, in: Capsule())
            .overlay(Capsule().stroke(Color.benah.brandNavy.opacity(0.25)))
            .foregroundStyle(Color.benah.brandNavy)
            .buttonStyle(.plain)
    }

    // MARK: Paying / done / failed

    private func status(icon: BenahIcon?, title: String, message: String) -> some View {
        VStack(spacing: Space.s16) {
            if let icon {
                BenahIconView(icon, size: 44)
                    .foregroundStyle(step == .done ? Color.benah.success : Color.benah.danger)
                    .modifier(PopIn())
                    .accessibilityHidden(true)
            } else {
                ProgressView().controlSize(.large)
            }
            Text(title)
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
            Text(message)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(Space.s24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// Method, time and reference of the payment that went through.
    @ViewBuilder
    private var receiptCard: some View {
        if let receipt {
            VStack(spacing: Space.s8) {
                LabeledContent("Paid with", value: receipt.method.title)
                LabeledContent("Status", value: "Waiting for the host")
                LabeledContent("Time", value: receipt.createdAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Reference", value: String(receipt.id.prefix(8)).uppercased())
            }
            .benahFont(.caption)
            .foregroundStyle(Color.benah.textSecondary)
            .padding(Space.s16)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, Space.s24)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Button

    @ViewBuilder
    private var bottomButton: some View {
        if step != .paying {
            BottomActionBar {
                switch step {
                case .review:
                    Button(hostFirstName.map { "Send to \($0)" } ?? "Send \((chosenAmount ?? .zero).formatted())") {
                        guard canPay else { showErrors = true; return }
                        startPaying()
                    }
                    .buttonStyle(.benah(.primary))
                case .paying:
                    EmptyView()
                case .done:
                    Button("Done") {
                        if showTip { tipAlert = true } else { dismiss() }
                    }
                    .buttonStyle(.benah(.primary))
                case .failed:
                    Button("Back") { step = .review }
                        .buttonStyle(.benah(.secondary))
                }
            }
        }
    }

    private func startPaying() {
        guard let pay = chosenAmount, pay > .zero else { return }
        paidAmount = pay
        step = .paying
        Task {
            do {
                if simulateDecline {
                    try await Task.sleep(for: .milliseconds(1200))
                    throw SimulatedDecline()
                }
                let ref = needsProof ? cleanReference : ""
                receipt = try await onPay(pay, method, ref.isEmpty ? nil : ref, screenshot?.base64EncodedString())
                if session.currentUser?.seenPaymentTip != true, var user = session.currentUser {
                    showTip = true
                    user.seenPaymentTip = true
                    try? await session.saveProfile(user)
                }
                step = .done
            } catch {
                step = .failed(error.localizedDescription)
            }
        }
    }
}

// MARK: - How each method is shown

extension PaymentRecord.Method {
    // By raw value, so a method added later (e.g. cash) still shows something sensible.
    var title: String {
        switch rawValue {
        case "applePay": "Apple Pay"
        case "benefitPay": "BenefitPay"
        case "card": "Card"
        case "cash": "Cash"
        case "bankTransfer": "Bank transfer"
        default: rawValue
        }
    }

    var symbol: String {
        switch rawValue {
        case "applePay": "apple.logo"
        case "benefitPay": "b.circle"
        case "card": "creditcard"
        case "bankTransfer": "building.columns"
        default: "banknote"
        }
    }
}

/// The done/failed icon pops in with a little bounce when it appears. (A symbol effect
/// can't do this: the icon is new on screen, so there's no change for it to react to.)
private struct PopIn: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown || reduceMotion ? 1 : 0.3)
            .onAppear {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.45)) { shown = true }
            }
    }
}

