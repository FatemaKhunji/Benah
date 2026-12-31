// JamiyaPaymentViews.swift
// Recording a payment, confirming it, covering a late member, and Money owed.
// Benah never moves money: people pay outside the app and record it here.

import PDFKit
import PhotosUI
import SwiftUI

// MARK: - Which sheet is open

enum JamiyaPaymentSheet: Identifiable {
    /// My own contribution, or paying back a debt.
    case record(JamiyaShare)
    case cover(JamiyaShare)
    /// A payment someone sent: answer it, or just look at it.
    case payment(JamiyaPayment)

    var id: String {
        switch self {
        case .record(let share): "record-\(share.id)"
        case .cover(let share): "cover-\(share.id)"
        case .payment(let payment): "payment-\(payment.id)"
        }
    }

    var isDetails: Bool {
        if case .payment = self { true } else { false }
    }
}

extension View {
    /// The payment sheets, shared by the active, completed and Money owed screens.
    func jamiyaPaymentSheets(_ jamiya: Jamiya, sheet: Binding<JamiyaPaymentSheet?>) -> some View {
        self.sheet(item: sheet) { item in
            NavigationStack {
                switch item {
                case .record(let share), .cover(let share):
                    RecordPaymentView(jamiya: jamiya, share: share) { sheet.wrappedValue = nil }
                case .payment(let payment): PaymentDetailsView(jamiya: jamiya, payment: jamiya.latest(payment)) { sheet.wrappedValue = nil }
                }
            }
            // Recording one has a form and the keyboard: full height.
            .fittedSheet(isOn: item.isDetails)
        }
    }
}

/// Opened from a "payment to check" notification: its details, unless another sheet is open.
private struct OpensNotifiedPayment: ViewModifier {
    let jamiya: Jamiya
    let myId: String?
    @Binding var sheet: JamiyaPaymentSheet?

    private var link: NotificationRouter.PaymentLink? {
        guard let link = NotificationRouter.shared.pendingPayment, link.jamiyaId == jamiya.id,
              jamiya.payments?[link.paymentId] != nil else { return nil }
        return link
    }

    func body(content: Content) -> some View {
        // A task, so only the page on screen opens it; the short wait lets that page finish opening.
        content.task(id: link) {
            guard let link else { return }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            NotificationRouter.shared.pendingPayment = nil
            guard link.isFresh, sheet == nil, let myId, let payment = jamiya.payments?[link.paymentId],
                  [jamiya.hostId, payment.payerId, payment.receiverId].contains(myId) else { return }
            sheet = .payment(payment)
        }
    }
}

extension View {
    func opensNotifiedPayment(in jamiya: Jamiya, myId: String?, sheet: Binding<JamiyaPaymentSheet?>) -> some View {
        modifier(OpensNotifiedPayment(jamiya: jamiya, myId: myId, sheet: sheet))
    }
}

private struct CloseToolbar: ToolbarContent {
    let close: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(action: close) { BenahIconView(.close, size: 18) }.accessibilityLabel("Close")
        }
    }
}

/// Why a save failed, inside the sheet and next to its button. (A toast would appear behind the sheet.)
private struct SheetProblem: View {
    let text: String?

    var body: some View {
        if let text {
            NoticeCard(icon: .alert, title: text, tone: .danger)
                .fixedSize(horizontal: false, vertical: true)
                .onAppear { AccessibilityNotification.Announcement(text).post() }
        }
    }
}

// MARK: - Screenshot

enum PaymentScreenshot {
    /// It's saved inside a Firestore document (1 MB at most), so it has to stay small.
    static let maxBytes = 480_000

    /// A readable JPEG under the limit, or nil if the picture can't be used.
    static func jpeg(from image: UIImage) -> Data? {
        for side in [1400.0, 1000.0, 700.0] {
            let smaller = image.resizedForUpload(maxSide: side)
            for quality in [0.7, 0.5, 0.35] {
                if let data = smaller.jpegData(compressionQuality: quality), data.count <= maxBytes { return data }
            }
        }
        return nil
    }

    /// The picture in a file the person chose. Banks share receipts as a PDF: its first page becomes a
    /// picture. nil if it can't be used (also a PDF with a password).
    static func image(fromFile url: URL) -> UIImage? {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data) ?? firstPage(ofPDF: data)
    }

    static func firstPage(ofPDF data: Data) -> UIImage? {
        guard let document = PDFDocument(data: data), !document.isLocked, let page = document.page(at: 0) else { return nil }
        // Large enough to read the small print (and the reference). `jpeg` makes it smaller after.
        let picture = page.thumbnail(of: CGSize(width: 2000, height: 2000), for: .cropBox)
        guard picture.size.width > 0, picture.size.height > 0 else { return nil }
        // On white: a PDF without a background would turn black as a JPEG.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: picture.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: picture.size))
            picture.draw(at: .zero)
        }
    }
}

/// Under the reference box while a receipt is being read. A quick reading never shows it.
struct ReadingReceiptLine: View {
    @State private var isSlow = false

    var body: some View {
        Text("Reading your receipt…")
            .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            .opacity(isSlow ? 1 : 0)
            .accessibilityHidden(!isSlow)
            .task {
                try? await Task.sleep(for: .milliseconds(500))
                if !Task.isCancelled { isSlow = true }
            }
    }
}

// MARK: - Record a payment

struct RecordPaymentView: View {
    let jamiya: Jamiya
    let share: JamiyaShare
    let onDone: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("jamiyaPayment.lastMethod") private var method: JamiyaPayment.Method = .benefitPay
    @State private var reference = ""
    /// What the last scan of the screenshot filled in. While `reference` still equals it, nobody changed it.
    @State private var scannedReference: String?
    @State private var scan: Task<Void, Never>?
    /// The screenshot was read, and no reference was found in it.
    @State private var scanFoundNothing = false
    @State private var screenshot: Data?
    @State private var picked: PhotosPickerItem?
    @State private var showSource = false
    @State private var showLibrary = false
    @State private var showFiles = false
    @State private var showErrors = false
    @State private var problem: String?
    @State private var busy = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var isCover: Bool { share.memberId != myId }
    private var isRepayment: Bool { !isCover && share.isDebt }
    /// A cover is paid to the round's receiver; everything else to whoever is owed.
    private var receiver: String { isCover ? share.receiverId : share.creditorId }
    private var details: PaymentDetails { PaymentDetails(method: method, reference: reference, screenshot: screenshot) }

    private var subtitle: String {
        let to = "to \(names.name(receiver))"
        if isCover { return "\(to) · for \(names.firstName(share.memberId)), round \(share.round)" }
        if isRepayment { return "\(to) · debt from \(jamiya.name), round \(share.round)" }
        return "\(to) · \(jamiya.name), round \(share.round)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                VStack(spacing: 2) {
                    Text(jamiya.monthlyContribution.formatted())
                        .benahFont(.amountXL).foregroundStyle(Color.benah.textPrimary)
                    Text(subtitle)
                        .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)

                VStack(alignment: .leading, spacing: Space.s8) {
                    Text("How did you pay?").benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
                    ForEach(JamiyaPayment.Method.allCases, id: \.self) { option in
                        SelectableCard(isSelected: method == option) { method = option } content: {
                            PaymentMethodIcon(method: option.record)
                            Text(option.title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                        }
                    }
                }

                screenshotField

                VStack(alignment: .leading, spacing: 6) {
                    BenahTextArea(label: method.needsProof ? "Reference number" : "Reference number (optional)",
                                  text: $reference, placeholder: "From your payment receipt",
                                  isRequired: method.needsProof,
                                  error: showErrors && method.needsProof && details.cleanReference.isEmpty
                                    ? "Enter the reference number" : nil,
                                  maxLength: 60, showsCounter: false, singleLine: true)
                        .autocorrectionDisabled()
                    if let scannedReference, reference == scannedReference {
                        Text("Read from your receipt. Check it's right.")
                            .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    } else if scan != nil, details.cleanReference.isEmpty {
                        ReadingReceiptLine()
                    } else if scanFoundNothing, !(method.needsProof && showErrors), details.cleanReference.isEmpty {
                        Text(method.needsProof ? "Couldn't read it. Type it from your receipt."
                                               : "No reference number found. You can leave it empty.")
                            .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
                }
            }
            .padding(Space.s20)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                SheetProblem(text: problem)
                Button { Task { await send() } } label: {
                    if busy { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Send to \(names.firstName(receiver))") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(busy)
                .needsConnection()
            }
        }
        .benahScreenBackground()
        .navigationTitle(isRepayment ? "Record repayment" : "Record payment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { CloseToolbar(close: onDone) }
        .interactiveDismissDisabled(busy)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task { await load(item) }
        }
        .onDisappear { scan?.cancel() }
    }

    private var screenshotField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                Text(method.needsProof ? "Screenshot or PDF" : "Screenshot or PDF (optional)")
                    .benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
                if method.needsProof {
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
                    Label("Add screenshot or PDF", systemImage: "arrow.up.circle")
                }
                .buttonStyle(.benah(.secondary))
                if showErrors && method.needsProof {
                    Text("Add a screenshot or PDF of the payment").benahFont(.caption).foregroundStyle(Color.benah.danger)
                }
            }
            Text(whoSees).benahFont(.caption).foregroundStyle(Color.benah.textTertiary)
        }
        .confirmationDialog("Add payment proof", isPresented: $showSource, titleVisibility: .visible) {
            Button("Choose from photos") { showLibrary = true }
            Button("Choose from files (PDF)") { showFiles = true }
            Button("Cancel", role: .cancel) {}
        }
        .photosPicker(isPresented: $showLibrary, selection: $picked, matching: .images)
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image, .pdf]) { result in
            guard case .success(let url) = result else { return }
            use(PaymentScreenshot.image(fromFile: url), fileName: url.lastPathComponent)
        }
    }

    private var whoSees: String {
        let who = jamiya.hostId == receiver || jamiya.hostId == myId
            ? "Only you and \(jamiya.hostId == receiver ? names.firstName(receiver) + ", the host," : names.firstName(receiver)) can see it"
            : "Only you, \(names.firstName(receiver)) and the host can see it"
        return "\(who). Benah's team can too if the payment is reported."
    }

    private func load(_ item: PhotosPickerItem) async {
        defer { picked = nil }
        let data = try? await item.loadTransferable(type: Data.self)
        use(data.flatMap(UIImage.init(data:)))
    }

    /// Keeps the picture (made small enough to save) and reads its reference.
    private func use(_ image: UIImage?, fileName: String? = nil) {
        if let image, let jpeg = PaymentScreenshot.jpeg(from: image) {
            screenshot = jpeg
            problem = nil
            readReference(from: image, fileName: fileName)
        } else {
            problem = "That file couldn't be used. Try another one, or a screenshot of it."
        }
    }

    /// Reads the reference in the background. Sending never waits for it, and what the member
    /// typed is never replaced. A file's name is only used when the page shows no reference.
    private func readReference(from image: UIImage, fileName: String?) {
        forgetScan()
        scan = Task {
            let found = await ReceiptScanner.reference(in: image, fileName: fileName)
            guard !Task.isCancelled else { return }
            scan = nil
            guard let found else {
                scanFoundNothing = true
                return
            }
            guard !busy, details.cleanReference.isEmpty else { return }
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

    private func send() async {
        guard details.isComplete else { showErrors = true; return }
        guard let me = session.currentUser else { return }
        problem = nil
        busy = true
        defer { busy = false }
        do {
            try await JamiyaService(store: session.store, me: me)
                .recordPayment(details, for: share.memberId, round: share.round, in: jamiya.id)
            toasts.show("Sent to \(names.firstName(receiver)) to confirm", tone: .success, reduceMotion: reduceMotion)
            onDone()
        } catch {
            problem = JamiyaPaymentProblem.text(for: error, couldNot: "send this")
        }
    }
}

// MARK: - Confirm (or look at) a payment

struct PaymentDetailsView: View {
    let jamiya: Jamiya
    let payment: JamiyaPayment
    /// Opened from another payment's details: Back instead of Close.
    var isPushed = false
    let onDone: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var openRefused: JamiyaPayment?
    @State private var showReport = false
    @State private var proof: JamiyaPaymentProof?
    @State private var proofFailed = false
    @State private var confirmReceipt = false
    @State private var confirmRejection = false
    @State private var problem: String?
    @State private var busy = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var canAnswer: Bool { myId.map { jamiya.canAnswer(payment, by: $0) } ?? false }
    private var isReceiver: Bool { payment.receiverId == myId }
    private var isRepayment: Bool { payment.kind == .repayment }
    private var receiverName: String { names.firstName(payment.receiverId) }
    private var image: UIImage? {
        proof?.imageBase64.flatMap { Data(base64Encoded: $0) }.flatMap(UIImage.init(data:))
    }

    /// Opened from a round that is over: nothing left to answer.
    private var isConfirmed: Bool { payment.status == .confirmed }
    /// The receiver said it didn't arrive, or Benah's team decided so. Only to look at.
    private var isRefused: Bool { payment.status == .rejected }
    private var byBenah: Bool { jamiya.decidedByBenah(payment) }
    private var canReport: Bool { jamiya.canReport(payment, by: myId) }
    private var badge: (text: String, tone: BadgeTone)? {
        if isConfirmed { return ("Paid", .success) }
        if isRefused { return ("Not received", .danger) }
        return canAnswer ? nil : ("Sent", .info)
    }
    /// Covered, and the repayment to whoever covered it didn't arrive.
    private var refusedRepayment: JamiyaPayment? {
        guard payment.kind == .cover, isConfirmed,
              let share = jamiya.ledger().share(round: payment.round, member: payment.memberId), share.cover?.id == payment.id
        else { return nil }
        return jamiya.refusedPayment(of: share, for: myId)
    }
    private var detail: String {
        if byBenah { return "Benah's team decided it \(isConfirmed ? "was" : "wasn't") received" }
        if isRefused {
            let who = payment.answeredBy ?? payment.receiverId
            return who == myId ? "You said it didn't arrive" : "\(names.firstName(who)) says it didn't arrive"
        }
        return payment.payerId == myId && !isConfirmed ? jamiya.waitingText(for: payment, me: myId, receiver: receiverName) : says
    }
    /// "Ali says they paid you BHD 50.000. Check your bank or BenefitPay first. You can't undo this."
    private var receiptWarning: String {
        let amount = jamiya.monthlyContribution.formatted()
        let said = "\(names.firstName(payment.payerId)) says they paid you \(isRepayment ? "back " : "")\(amount)"
        return payment.method == .cash ? "\(said) in cash. You can't undo this."
            : "\(said). Check your bank or BenefitPay first. You can't undo this."
    }
    private var says: String {
        let whom = isReceiver ? "you" : receiverName
        if isConfirmed {
            let paid = "Paid \(whom)"
            return payment.kind == .cover ? "\(paid) for \(names.firstName(payment.memberId)), round \(payment.round)" : "\(paid) for round \(payment.round)"
        }
        return switch payment.kind {
        case .repayment: "says they paid \(whom) back"
        case .cover: "says they paid \(whom) for \(names.firstName(payment.memberId)), round \(payment.round)"
        default: "says they paid \(whom) for round \(payment.round)"
        }
    }

    var body: some View {
        // This page stays open after a report: its "sent" message shows here, not behind it.
        // Not an `if`: the page would start again (and close its screenshot) when the payment is answered.
        page.toastHost(isOn: canReport)
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                MemberRow(name: names.you(payment.payerId, me: myId),
                          detail: detail, badge: badge?.text, badgeTone: badge?.tone ?? .neutral, avatarName: names.name(payment.payerId))
                    .benahCard()

                VStack(spacing: Space.s12) {
                    if isRepayment { InfoRow(label: "Debt", value: "\(jamiya.name), round \(payment.round)") }
                    if isRefused || byBenah {
                        InfoRow(label: "Paid to", value: isReceiver ? "You" : names.name(payment.receiverId))
                        if !isRepayment {
                            InfoRow(label: "For", value: payment.kind == .cover
                                    ? "\(payment.memberId == myId ? "You" : names.firstName(payment.memberId)), round \(payment.round)" : "Round \(payment.round)")
                        }
                    }
                    InfoRow(label: "Amount", value: jamiya.monthlyContribution.formatted())
                    InfoRow(label: "Paid by", value: payment.method.title, method: payment.method)
                    if let reference = proof?.reference, !reference.isEmpty {
                        InfoRow(label: "Reference", value: reference)
                    }
                    InfoRow(label: "Sent", value: payment.sentAt.formatted(
                        Date.FormatStyle(date: .abbreviated, time: .shortened).inBahrain))
                }
                .benahCard()

                if let image {
                    PaymentScreenshotButton(image: image)
                } else if payment.hasProof && proof == nil {
                    if proofFailed {
                        Button("Couldn't load the reference. Try again") { Task { await loadProof() } }
                            .buttonStyle(.benah(.secondary))
                    } else {
                        SkeletonBlock(height: 120, cornerRadius: Radius.md)
                            .accessibilityElement()
                            .accessibilityLabel("Loading")
                    }
                }
                if payment.isOnlyOnThisPhone {
                    Text("Saving this. In a few seconds you can report a mistake here.")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if canReport {
                    if isConfirmed {
                        Text("Marked it as paid by mistake? Report it, and Benah's team can change it to not paid.")
                            .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button("Report a problem") { showReport = true }
                        .buttonStyle(.benah(.tertiary))
                }
                if let refusedRepayment {
                    RefusedPaymentRow(payment: refusedRepayment, myId: myId) { openRefused = refusedRepayment }
                }
            }
            .padding(Space.s20)
        }
        .setsSheetHeight(isOn: !isPushed)
        .safeAreaInset(edge: .bottom) {
            if canAnswer {
                BottomActionBar {
                    SheetProblem(text: problem)
                    Button("I received it") { confirmReceipt = true }
                        .buttonStyle(.benah(.primary))
                    Button("I didn't receive it") { confirmRejection = true }
                        .buttonStyle(.benah(.tertiary))
                }
                .disabled(busy)
                .needsConnection()
            }
        }
        .benahScreenBackground()
        .navigationTitle(canAnswer ? (isRepayment ? "Confirm repayment" : "Confirm payment")
                                   : (isRepayment ? "Repayment" : "Payment"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !isPushed { CloseToolbar(close: onDone) } }
        .navigationDestination(item: $openRefused) {
            PaymentDetailsView(jamiya: jamiya, payment: jamiya.latest($0), isPushed: true, onDone: onDone)
        }
        .sheet(isPresented: $showReport) {
            ReportProblemView(groupId: jamiya.id, groupName: jamiya.name, module: .jamiya,
                              memberIds: jamiya.memberIds, payment: payment,
                              reason: ReportReason.forPayment(payment, by: myId).first ?? "",
                              details: jamiya.reportLine(for: payment) { names.name($0) })
        }
        .alert("Did you get the money?", isPresented: $confirmReceipt) {
            Button("Yes, I received it") { Task { await answer(true) } }
            Button("Not yet", role: .cancel) {}
        } message: {
            Text(receiptWarning)
        }
        .alert("Not received?", isPresented: $confirmRejection) {
            Button("Not received", role: .destructive) { Task { await answer(false) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(names.firstName(payment.payerId)) will be asked to check it and record it again.")
        }
        .task { await loadProof() }
    }

    private func loadProof() async {
        guard let me = session.currentUser, payment.hasProof else { return }
        proofFailed = false
        do {
            proof = try await JamiyaService(store: session.store, me: me).proof(of: payment, in: jamiya.id)
            proofFailed = proof == nil
        } catch {
            proofFailed = true
        }
    }

    private func answer(_ received: Bool) async {
        guard let me = session.currentUser else { return }
        problem = nil
        busy = true
        defer { busy = false }
        do {
            try await JamiyaService(store: session.store, me: me)
                .answerPayment(payment.id, received: received, in: jamiya.id)
            toasts.show(received ? "Payment confirmed" : "\(names.firstName(payment.payerId)) will check it",
                        tone: .success, reduceMotion: reduceMotion)
            onDone()
        } catch {
            problem = JamiyaPaymentProblem.text(for: error, couldNot: "save your answer")
        }
    }
}

/// A payment's screenshot. A tap opens it full screen. (Also in the admin's report page.)
struct PaymentScreenshotButton: View {
    let image: UIImage
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            Image(uiImage: image).resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: 280)
                .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Payment screenshot")
        .accessibilityHint("Opens it full screen")
        .fullScreenCover(isPresented: $isOpen) {
            NavigationStack {
                ZoomableImage(image: image)
                    .toolbar { CloseToolbar { isOpen = false } }
            }
        }
    }
}

/// Opens fitted to the screen. Pinch or double-tap to zoom in, drag to move around.
private struct ZoomableImage: View {
    let image: UIImage
    @State private var zoom: CGFloat = 1
    @State private var pinch: CGFloat = 1

    var body: some View {
        GeometryReader { proxy in
            let scale = min(max(zoom * pinch, 1), 5)
            ScrollView([.vertical, .horizontal], showsIndicators: false) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: proxy.size.width * scale, height: proxy.size.height * scale)
                    .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
            }
            .defaultScrollAnchor(.center)
            .gesture(MagnifyGesture()
                .onChanged { pinch = $0.magnification }
                .onEnded { value in
                    zoom = min(max(zoom * value.magnification, 1), 5)
                    pinch = 1
                })
            .onTapGesture(count: 2) { withAnimation { zoom = zoom > 1 ? 1 : 2.5 } }
        }
    }
}

extension Jamiya {
    /// Under a payment that waits for its answer. After 3 days the payer sees how long it has been.
    func waitingText(for payment: JamiyaPayment, me: String?, receiver: String, now: Date = .now) -> String {
        payment.payerId == me && isUnanswered(payment, now: now)
            ? "\(receiver) hasn't answered for \(daysWaited(payment, now: now)) days" : "\(receiver) hasn't confirmed it yet"
    }
}

/// In a debt's sheet, or a cover's details: opens the payment that wasn't received.
private struct RefusedPaymentRow: View {
    let payment: JamiyaPayment
    let myId: String?
    let open: () -> Void

    var body: some View {
        let whose = payment.payerId == myId ? "Your" : "\(MemberNames.shared.firstName(payment.payerId))'s"
        QuietRow(title: "\(whose) \(payment.kind == .repayment ? "repayment" : "payment")",
                 status: "Not received", color: Color.benah.danger, open: open)
    }
}

// MARK: - Money owed

/// Every open debt, both ways: in all my Jam'iyas, or in one. A row opens that one debt.
struct MoneyOwedView: View {
    /// Starts with the list from the page before it, then listens itself: that page stops listening while this one covers it.
    @State private var live: [Jamiya]
    let myId: String
    /// Only this Jam'iya's debts. Nil: all of them.
    let onlyJamiyaId: String?

    @Environment(AppSession.self) private var session
    @State private var openDebt: JamiyaDebt?

    private var names: MemberNames { MemberNames.shared }
    /// With the cash I just marked: that debt is gone, and Undo brings it back.
    private var jamiyas: [Jamiya] { live.map(\.withMarkedCash) }

    init(jamiyas: [Jamiya], myId: String) {
        _live = State(initialValue: jamiyas)
        self.myId = myId
        onlyJamiyaId = nil
    }

    init(jamiya: Jamiya, myId: String) {
        _live = State(initialValue: [jamiya])
        self.myId = myId
        onlyJamiyaId = jamiya.id
    }

    var body: some View {
        let jamiyas = jamiyas, summary = jamiyas.moneyOwed(for: myId)
        let people = Set((summary.owedToMe + summary.iOwe).flatMap { [$0.share.memberId, $0.share.creditorId, $0.share.receiverId] }).sorted()
        let bothWays = !summary.owedToMe.isEmpty && !summary.iOwe.isEmpty
        ScrollView {
            if summary.isEmpty {
                ContentUnavailableView("Nothing owed", systemImage: "checkmark.circle")
                    .padding(.top, 120)
            } else {
                VStack(alignment: .leading, spacing: Space.s16) {
                    // One debt: its row has the amount already.
                    let isOne = summary.owedToMe.count + summary.iOwe.count == 1
                    if !isOne { total(summary) }
                    section(bothWays || isOne ? "Owed to you" : nil, summary.owedToMe)
                    section(bothWays || isOne ? "You owe" : nil, summary.iOwe)
                }
                .padding(Space.s20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        .navigationTitle("Money owed")
        .navigationBarTitleDisplayMode(.inline)
        .debtSheet($openDebt, in: jamiyas)
        .task { await listen() }
        .task(id: people) { await names.load(people, from: session.store) }
    }

    private func listen() async {
        while !Task.isCancelled {
            do {
                for try await items in session.store.listen(Jamiya.self, in: FirestorePath.jamiyas,
                                                           whereArray: "memberIds", contains: myId) {
                    live = items.filter { onlyJamiyaId == nil || $0.id == onlyJamiyaId }
                }
                return
            } catch {
                try? await Task.sleep(for: .seconds(5)) // no connection: keep what's shown and try again
            }
        }
    }

    /// What I'm owed, with what I owe under it. Only what I owe when nobody owes me.
    private func total(_ summary: MoneyOwedSummary) -> some View {
        let owed = !summary.owedToMe.isEmpty
        return VStack(spacing: 2) {
            Text(owed ? "You're owed" : "You owe").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            Text((owed ? summary.totalOwedToMe : summary.totalIOwe).formatted())
                .benahFont(.amountXL)
                .foregroundStyle(owed ? Color.benah.success : Color.benah.danger)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if owed && !summary.iOwe.isEmpty {
                Text("You owe \(summary.totalIOwe.formatted())").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.s12)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func section(_ title: String?, _ debts: [JamiyaDebt]) -> some View {
        if !debts.isEmpty {
            VStack(alignment: .leading, spacing: Space.s8) {
                if let title {
                    Text(title).benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                }
                VStack(spacing: Space.s16) {
                    ForEach(debts) { debt in
                        DebtRow(debt: debt, myId: myId) { openDebt = debt }
                    }
                }
                .benahCard()
            }
        }
    }
}

/// One debt of mine, or to me: the other person, the amount and the round.
struct DebtRow: View {
    let debt: JamiyaDebt
    let myId: String
    let open: () -> Void

    var body: some View {
        let share = debt.share
        let iOwe = share.memberId == myId
        let person = MemberNames.shared.name(iOwe ? share.creditorId : share.memberId)
        let waiting = share.waitingPayment.map { $0.receiverId == myId ? " · to check" : " · sent" } ?? ""
        Button(action: open) {
            HStack(spacing: Space.s12) {
                AvatarView(initials: person.initials)
                VStack(alignment: .leading, spacing: 2) {
                    // The amount shares the name's line, so the line below has the full width.
                    HStack(alignment: .firstTextBaseline, spacing: Space.s8) {
                        Text(person).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Text(debt.amount.short).lineLimit(1).fixedSize()
                            .foregroundStyle(iOwe ? Color.benah.danger : Color.benah.textPrimary)
                    }
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                    Text("\(debt.jamiyaName) · round \(share.round)\(waiting)")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                RowArrow()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(iOwe ? "You owe this" : "Owed to you")
        .accessibilityHint("Opens this debt")
    }
}

// MARK: - One debt

extension View {
    /// One debt in a small sheet. `jamiyas` is the live list, so the sheet follows what happens to the debt.
    func debtSheet(_ debt: Binding<JamiyaDebt?>, in jamiyas: [Jamiya]) -> some View {
        sheet(item: debt) { item in
            if let jamiya = jamiyas.first(where: { $0.id == item.jamiyaId }) {
                DebtSheet(jamiya: jamiya, debt: item)
            }
        }
    }
}

/// The top of the small sheet: the person on the left, and next to them who owes, how much, and from which round.
private struct DebtHeader: View {
    let person: String
    let title: String
    let debt: JamiyaDebt

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Space.s16))
        layout {
            AvatarView(initials: person.initials, size: .extraLarge)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("BHD").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textSecondary)
                    Text(debt.amount.shortNumber).benahFont(.displayLarge).foregroundStyle(Color.benah.textPrimary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(debt.amount.formatted())
                Text("\(debt.jamiyaName) · round \(debt.share.round)")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A round button with its name and what it does, with the same symbols and colours as behind a row (RowAction). One of three next to each other, or a row when the text is very large.
private struct DebtButton: View {
    let kind: RowAction
    let line: String
    /// The whole action, for VoiceOver.
    let spoken: String
    var isOn = true
    let run: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        let works = isOn && Connectivity.shared.isOnline
        let layout = isLarge ? AnyLayout(HStackLayout(spacing: Space.s16)) : AnyLayout(VStackLayout(spacing: Space.s8))
        Button(action: run) {
            layout {
                Image(systemName: kind.symbol).font(.system(size: 21, weight: .medium))
                    .foregroundStyle(works ? kind.sign : Color.benah.textSecondary)
                    .frame(width: 56, height: 56)
                    .background(works ? kind.tint : Color.benah.bgSunken, in: Circle())
                    .opacity(works ? 1 : 0.5)
                VStack(alignment: isLarge ? .leading : .center, spacing: 0) {
                    Text(kind.title).benahFont(.captionStrong)
                        .foregroundStyle(works ? Color.benah.textPrimary : Color.benah.textSecondary)
                    Text(line).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                .multilineTextAlignment(isLarge ? .leading : .center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: isLarge ? .leading : .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isOn)
        .needsConnection()
        .accessibilityLabel(spoken)
    }
}

/// A sheet exactly as tall as its content (it scrolls when the text is very large).
private struct SmallSheet<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 340

    var body: some View {
        ScrollView {
            VStack(spacing: Space.s20) { content }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s32)
                .padding(.bottom, Space.s12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.benah.bgCanvas)
    }
}

/// One debt between me and one person: remind, forgive, check or repay. Closes once it's settled.
private struct DebtSheet: View {
    let jamiya: Jamiya
    let debt: JamiyaDebt

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The forms open on top of this sheet, which stays open under them.
    @State private var form: JamiyaPaymentSheet?
    @State private var confirmForgive = false
    @State private var problem: String?
    @State private var busy = false
    /// The last time it was still open: what the sheet keeps showing while it closes.
    @State private var last: JamiyaShare?

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var service: JamiyaService? {
        session.currentUser.map { JamiyaService(store: session.store, me: $0) }
    }
    /// The debt as it is now. Nil once it's settled, or owed to someone else.
    private var current: JamiyaShare? {
        jamiya.ledger().share(round: debt.share.round, member: debt.share.memberId)
            .flatMap { $0.isOpenDebt && $0.creditorId == debt.share.creditorId ? $0 : nil }
    }

    var body: some View {
        let share = current ?? last ?? debt.share
        let iOwe = share.memberId == myId
        let person = iOwe ? share.creditorId : share.memberId
        let first = names.firstName(person)
        SmallSheet {
            DebtHeader(person: names.name(person), title: iOwe ? "You owe \(names.name(person))" : "\(names.name(person)) owes you", debt: debt)
            if let refused = jamiya.refusedPayment(of: share, for: myId) {
                RefusedPaymentRow(payment: refused, myId: myId) { form = .payment(refused) }
            }
            VStack(spacing: Space.s8) {
                SheetProblem(text: problem)
                if iOwe { owingActions(share, first) } else { owedActions(share, first) }
            }
            .disabled(busy)
        }
        .followsReminders(of: jamiya.id, isOn: !iOwe)
        .jamiyaPaymentSheets(jamiya, sheet: $form)
        .alert("Forgive this debt?", isPresented: $confirmForgive) {
            Button("Forgive", role: .destructive) { Task { await forgive(share) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(first) won't owe you \(debt.amount.formatted()) any more. This can't be undone.")
        }
        .onChange(of: current, initial: true) { _, share in if let share { last = share } }
        .onChange(of: current == nil, initial: true) { _, settled in if settled { dismiss() } }
    }

    @ViewBuilder private func owedActions(_ share: JamiyaShare, _ first: String) -> some View {
        if let payment = share.waitingPayment {
            Button(payment.kind == .repayment ? "Check the repayment" : "Check the payment") { form = .payment(payment) }
                .buttonStyle(.benah(.primary))
        } else {
            let next = JamiyaRemindLimit.shared.next(share.memberId, in: jamiya.id, by: myId)
            let again = next.map { "Again at \($0.formatted(date: .omitted, time: .shortened))" }
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s16))
                : AnyLayout(HStackLayout(alignment: .top, spacing: Space.s8))
            layout {
                DebtButton(kind: .remind, line: again ?? "Sends a reminder",
                           spoken: again.map { "\(first) was reminded. \($0)" } ?? "Send \(first) a reminder", isOn: next == nil) {
                    Task { await remind(share) }
                }
                DebtButton(kind: .paidCash, line: "Marks it paid", spoken: "Mark \(first) as paid in cash") {
                    JamiyaCash.shared.markPaid(share, in: jamiya, session: session, toasts: toasts, reduceMotion: reduceMotion)
                    dismiss() // Undo is in the banner on the page
                }
                DebtButton(kind: .forgive, line: "Clears the debt", spoken: "Forgive \(first)'s debt") { confirmForgive = true }
            }
            .padding(.vertical, Space.s8)
        }
    }

    @ViewBuilder private func owingActions(_ share: JamiyaShare, _ first: String) -> some View {
        if let payment = share.waitingPayment {
            let covered = payment.kind == .cover ? "\(names.firstName(payment.payerId)) covered it. " : ""
            line("\(covered)\(jamiya.waitingText(for: payment, me: myId, receiver: first))")
            if jamiya.canReport(payment, by: myId) {
                Button("See the payment") { form = .payment(payment) }
                    .buttonStyle(.benah(.tertiary))
            }
        } else {
            if share.rejected != nil {
                line("\(first) didn't receive it. Check it with them, then record it again.")
            }
            Button("Record my repayment") { form = .record(share) }
                .buttonStyle(.benah(.primary))
        }
    }

    private func line(_ text: String) -> some View {
        Text(text).benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func remind(_ share: JamiyaShare) async {
        guard let service, !busy else { return }
        busy = true
        defer { busy = false }
        problem = JamiyaRemindLimit.problem(await service.remindToPay([share], in: jamiya))
        if problem == nil { AccessibilityNotification.Announcement("Reminder sent").post() }
    }

    private func forgive(_ share: JamiyaShare) async {
        problem = nil
        busy = true
        defer { busy = false }
        do {
            try await service?.forgive(share, in: jamiya.id)
            toasts.show("Debt forgiven", tone: .success, reduceMotion: reduceMotion)
        } catch {
            problem = JamiyaPaymentProblem.text(for: error, couldNot: "forgive this debt")
        }
    }
}
