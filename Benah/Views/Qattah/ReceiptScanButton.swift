// ReceiptScanButton.swift
// Task R1: "Scan receipt" under the bill total of the two splits (camera or a photo).
// The text is read on the phone; nothing is uploaded.

import SwiftUI
import PhotosUI

struct ReceiptScanButton: View {
    let viewModel: QattahSetupViewModel

    @State private var choosingSource = false
    @State private var showCamera = false
    @State private var showPhotos = false
    @State private var photo: PhotosPickerItem?
    @State private var isReading = false

    var body: some View {
        Button {
            if ReceiptCamera.isAvailable { choosingSource = true } else { showPhotos = true }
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
            Button("Use the camera") { showCamera = true }
            Button("Choose a photo") { showPhotos = true }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photo, matching: .images)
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
                let rows = try await ReceiptScanner.rows(in: pages, cropToPaper: cropToPaper)
                if !viewModel.applyScan(rows: rows) {
                    viewModel.errorMessage = "No prices found on this photo. Try again in good light, with the whole receipt in view."
                }
            } catch {
                viewModel.errorMessage = error.localizedDescription
            }
        }
    }
}
