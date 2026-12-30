// PaymentDetailView.swift
// One payment from Payment history, opened by tapping its row: the amount, which way the
// money went, who with, how, when, and the reference. The share icon in the top right sends
// a picture (PNG) of these details, like a screenshot of the page.
//
// 📘 Learning note: ImageRenderer
// ImageRenderer turns any SwiftUI view into a picture. We draw the details once more
// without the navigation bar, make a picture of that, and give it to ShareLink, which opens
// the iPhone's own share sheet (Messages, Save Image, Files…).

import SwiftUI

struct PaymentDetailView: View {
    let entry: PaymentEntry
    let groupName: String?
    /// The other person: who got the money, or who paid it.
    let otherId: String?

    @Environment(AppSession.self) private var session
    @Environment(\.colorScheme) private var colorScheme
    /// The picture the share icon sends. It is made again once the other person's name is known.
    @State private var sharePicture: Image?
    private var names: MemberNames { .shared }
    private var record: PaymentRecord { entry.record }

    private var otherName: String? { otherId.map { names.name($0) } }
    private var title: String { groupName ?? record.module.displayName }
    private var dateText: String {
        record.createdAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).inBahrain)
    }
    private var statusText: String {
        if entry.direction == .received { return "Received" }
        switch record.status {
        case .succeeded: return "Paid"
        case .processing: return "Processing"
        case .failed: return "Failed"
        }
    }
    private var statusTone: BadgeTone {
        if entry.direction == .received { return .success }
        switch record.status {
        case .succeeded: return .success
        case .processing: return .warning
        case .failed: return .danger
        }
    }

    var body: some View {
        ScrollView {
            details(showsScreenshotButton: true)
                .padding(Space.s20)
        }
        .benahScreenBackground()
        .navigationTitle("Payment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let sharePicture {
                    ShareLink(item: sharePicture, preview: SharePreview("Benah payment", image: sharePicture)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share")
                }
            }
        }
        .trackScreen("Payment details")
        .task {
            if let otherId { await names.load([otherId], from: session.store) }
            makeSharePicture()
        }
        // Light or dark mode changed while the screen is open: draw the picture again.
        .onChange(of: colorScheme) { makeSharePicture() }
    }

    /// The cards of this screen. On screen the receipt photo opens full size when tapped;
    /// in the shared picture it is just shown.
    private func details(showsScreenshotButton: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            VStack(spacing: Space.s8) {
                Text(record.amount.formatted())
                    .benahFont(.amountL)
                    .foregroundStyle(Color.benah.textPrimary)
                StatusBadge(statusText, tone: statusTone)
            }
            .frame(maxWidth: .infinity)
            .benahCard()

            VStack(spacing: Space.s12) {
                row("Type", Text(entry.direction.title))
                row(record.module.displayName, Text(title))
                if let round = record.round { row("Round", Text("\(round)")) }
                if let otherName {
                    row(entry.direction == .received ? "From" : "To", Text(otherName))
                }
                row("Method", HStack(spacing: 6) {
                    PaymentMethodIcon(method: record.method, style: .inline)
                    Text(record.method.title)
                })
                row("Date", Text(dateText))
                if let reference = record.reference, !reference.isEmpty {
                    row("Reference", Text(reference))
                }
            }
            .benahCard()

            if let image = record.screenshotBase64.flatMap({ Data(base64Encoded: $0) }).flatMap(UIImage.init(data:)) {
                if showsScreenshotButton {
                    PaymentScreenshotButton(image: image)
                } else {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: Radius.lg))
                }
            }
        }
    }

    /// A PNG of the details, in the same light or dark look as the app is showing now.
    private func makeSharePicture() {
        let page = details(showsScreenshotButton: false)
            .padding(Space.s20)
            .frame(width: 390)
            .background(Color.benah.bgCanvas)
            .environment(\.colorScheme, colorScheme)
        let renderer = ImageRenderer(content: page)
        renderer.scale = 3
        if let picture = renderer.uiImage { sharePicture = Image(uiImage: picture) }
    }

    private func row<Value: View>(_ label: String, _ value: Value) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            Spacer(minLength: Space.s12)
            value
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
