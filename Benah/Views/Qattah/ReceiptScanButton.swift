// ReceiptScanButton.swift
// Task R1: "Scan receipt" under the bill total of the two splits (camera, a photo or a file).
// The text is read on the phone; nothing is uploaded.

import SwiftUI
import PhotosUI

/// Shown above the button after a scan that didn't go well. Small and easy to ignore: whatever
/// was read is already filled in below, and nothing has to be tapped.
struct ReceiptPhotoTipCard: View {
    let tip: ReceiptPhotoTip
    /// They tried again already: offer typing instead of the same advice.
    let isSecondTry: Bool
    /// Some lines were read: they can be corrected, and the total follows them.
    let hasItems: Bool
    let onClose: () -> Void

    private var advice: String { isSecondTry ? ReceiptPhotoTip.wayOut(hasItems: hasItems) : tip.advice }

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            BenahIconView(tip == .unclear ? .image : .sun, size: 20)
                .foregroundStyle(Color.benah.qattah)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(tip.title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(advice)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button(action: onClose) {
                BenahIconView(.close, size: 12)
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(-Space.s12)
            .accessibilityLabel("Hide this tip")
        }
        .padding(Space.s12)
        .background(Color.benah.qattahTint.opacity(0.5), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .onAppear { UIAccessibility.post(notification: .announcement, argument: tip.title + ". " + advice) }
    }
}

struct ReceiptScanButton: View {
    let viewModel: QattahSetupViewModel

    @State private var choosingSource = false
    @State private var showCamera = false
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var photo: PhotosPickerItem?
    @State private var isReading = false

    var body: some View {
        Button {
            choosingSource = true
        } label: {
            HStack(spacing: Space.s8) {
                if isReading { ProgressView() } else { BenahIconView(.scan, size: 20) }
                Text(title)
                    .benahFont(.bodyMStrong)
            }
            .foregroundStyle(Color.benah.qattah)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isReading)
        .confirmationDialog("Scan the receipt", isPresented: $choosingSource) {
            if ReceiptCamera.isAvailable {
                Button("Use the camera") { showCamera = true }
            }
            Button("Choose a photo") { showPhotos = true }
            Button("Choose from files") { showFiles = true }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photo, matching: .images)
        .fileImporter(isPresented: $showFiles, allowedContentTypes: ReceiptFile.types) { result in
            guard case .success(let url) = result else { return }
            isReading = true
            Task {
                let file = await ReceiptFile.pages(at: url)
                isReading = false
                if let file { read(file.images, cropToPaper: file.isPhoto) } else {
                    viewModel.errorMessage = "Couldn't open this file. Try a photo or a PDF without a password."
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            ReceiptCamera { pages in
                showCamera = false
                read(pages, cropToPaper: false) // the camera already crops
            }
            .ignoresSafeArea()
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                photo = nil
                if let data, let image = UIImage(data: data) { read([image], cropToPaper: true) } else {
                    viewModel.errorMessage = ReceiptScanner.Failure().localizedDescription
                }
            }
        }
    }

    private var title: String {
        if isReading { return "Reading the receipt…" }
        return viewModel.items.isEmpty ? "Scan receipt" : "Scan again"
    }

    /// Reads the photos' text and fills the bill total and the items.
    private func read(_ pages: [UIImage], cropToPaper: Bool) {
        guard !pages.isEmpty else { return }
        isReading = true
        Task {
            defer { isReading = false }
            do {
                let scan = try await ReceiptScanner.scan(pages, cropToPaper: cropToPaper)
                withAnimation { viewModel.applyScan(rows: scan.rows, light: scan.light) }
            } catch {
                viewModel.errorMessage = error.localizedDescription
            }
        }
    }
}
