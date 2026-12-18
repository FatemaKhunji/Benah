// ReceiptCamera.swift
// Task R1: Apple's document camera. Point it at the receipt: it finds the edges, takes the
// photo by itself and straightens it. Several pages (a long receipt) are fine.
//
// 📘 Learning note: UIViewControllerRepresentable
// VisionKit's camera is a UIKit screen. This small wrapper lets SwiftUI show it, and the
// Coordinator receives the photos when the person taps Save.
// The Simulator has no camera (`isAvailable` is false): use "Choose a photo" there.

import SwiftUI
import VisionKit

struct ReceiptCamera: UIViewControllerRepresentable {
    /// The pages taken; empty if cancelled.
    var onFinish: ([UIImage]) -> Void

    static var isAvailable: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: ([UIImage]) -> Void
        init(onFinish: @escaping ([UIImage]) -> Void) { self.onFinish = onFinish }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                          didFinishWith scan: VNDocumentCameraScan) {
            onFinish((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onFinish([])
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                          didFailWithError error: Error) {
            onFinish([])
        }
    }
}
