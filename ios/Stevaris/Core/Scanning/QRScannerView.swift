import AVFoundation
import SwiftUI
import UIKit

/// `UIViewControllerRepresentable` wrapping a QR-scanning `AVCaptureSession`.
///
/// Hand-rolled with AVFoundation (rather than VisionKit's
/// `DataScannerViewController`) so the minimum deployment target can stay at
/// iOS 16 without extra per-device-capability availability checks --
/// `AVCaptureMetadataOutput` has scanned QR codes since iOS 7.
public struct QRScannerView: UIViewControllerRepresentable {
    public var onScan: (String) -> Void

    public init(onScan: @escaping (String) -> Void) {
        self.onScan = onScan
    }

    public func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.onScan = onScan
        return controller
    }

    public func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {}
}

public final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onScan: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    /// Debounces repeat detections of the same code across consecutive frames
    /// (a QR held steady in view fires the delegate many times a second).
    /// Auto-clears after a short delay rather than needing the SwiftUI parent
    /// to reach back into this controller -- if the resolved code turned out
    /// invalid/not-found, the user can just hold the camera up again.
    private var hasScanned = false

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureSession()
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard !session.inputs.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async { [session] in
            if !session.isRunning { session.startRunning() }
        }
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        DispatchQueue.global(qos: .userInitiated).async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    private func configureSession() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer
    }

    public func metadataOutput(_ output: AVCaptureMetadataOutput,
                               didOutput metadataObjects: [AVMetadataObject],
                               from connection: AVCaptureConnection) {
        guard !hasScanned,
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              object.type == .qr,
              let value = object.stringValue else { return }
        hasScanned = true
        onScan?(value)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.hasScanned = false
        }
    }
}
