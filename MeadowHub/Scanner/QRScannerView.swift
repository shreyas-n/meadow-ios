//
//  QRScannerView.swift
//  MeadowHub
//
//  Live camera that reports QR code contents.
//

import AVFoundation
import SwiftUI

struct QRScannerView: UIViewRepresentable {
    let onCode: (String) -> Void

    func makeUIView(context: Context) -> QRScannerUIView {
        let view = QRScannerUIView()
        view.onCode = onCode
        view.start()
        return view
    }

    func updateUIView(_ view: QRScannerUIView, context: Context) {
        view.onCode = onCode
    }

    static func dismantleUIView(_ view: QRScannerUIView, coordinator: ()) {
        view.stop()
    }

    /// False on the simulator and on devices without a usable camera.
    static var isCameraAvailable: Bool {
        AVCaptureDevice.default(for: .video) != nil
    }
}

final class QRScannerUIView: UIView {
    var onCode: ((String) -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "so.meadow.MeadowHub.qr-scanner")
    private var lastCode: String?

    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    private var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    func start() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else { return }

        let output = AVCaptureMetadataOutput()
        session.beginConfiguration()
        session.addInput(input)
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        session.commitConfiguration()

        previewLayer.session = session
        previewLayer.videoGravity = .resizeAspectFill

        // startRunning blocks, so keep it off the main thread.
        nonisolated(unsafe) let session = session
        sessionQueue.async { session.startRunning() }
    }

    func stop() {
        nonisolated(unsafe) let session = session
        sessionQueue.async { session.stopRunning() }
    }
}

extension QRScannerUIView: @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let code = (metadataObjects.first as? AVMetadataMachineReadableCodeObject)?.stringValue,
              code != lastCode
        else { return }
        // The same code fires many times a second; only report it once.
        lastCode = code
        onCode?(code)
    }
}
