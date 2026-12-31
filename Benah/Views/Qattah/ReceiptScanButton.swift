// ReceiptScanButton.swift
// Task R1: "Scan receipt" under the bill total of the two splits (camera, a photo or a file).
// The text is read on the phone; nothing is uploaded.

import SwiftUI
import PhotosUI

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
            if ReceiptLiveCamera.isAvailable {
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
            // Guides the person, and reads the receipt before it closes.
            ReceiptLiveCamera(onFinish: { rows in
                showCamera = false
                _ = viewModel.applyScan(rows: rows)
            }, onCancel: { showCamera = false })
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
                if !viewModel.applyScan(rows: scan.rows) {
                    let tip = scan.light ?? .unclear
                    viewModel.errorMessage = "\(tip.title). \(tip.advice)"
                }
            } catch {
                viewModel.errorMessage = error.localizedDescription
            }
        }
    }
}
