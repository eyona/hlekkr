import AVFoundation
import SwiftUI

/// A QR code from the core: one string of 0 and 1 per row, quiet zone included.
struct QrCode: View {
    var rows: [String]

    var body: some View {
        Canvas { context, size in
            let cell = size.width / CGFloat(max(rows.count, 1))
            var black = Path()
            for (y, row) in rows.enumerated() {
                for (x, c) in row.enumerated() where c == "1" {
                    black.addRect(CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell + 0.3, height: cell + 0.3))
                }
            }
            context.fill(black, with: .color(.black))
        }
        .aspectRatio(1, contentMode: .fit)
        .padding(4)
        .background(.white, in: .rect(cornerRadius: 24))
        .accessibilityElement()
    }
}

/// The camera, reading QR codes: asks for it, and explains, with the way to
/// the settings, if the person said no. `onCode` gets each code once.
struct Scanner: View {
    @Environment(\.openURL) private var openURL
    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)
    var onCode: (String) -> Void

    var body: some View {
        Group {
            if access == .denied || access == .restricted {
                VStack(spacing: 12) {
                    Outcome(symbol: "camera", color: .runic, title: tr("camera_needed"), text: tr("camera_needed_text"))
                    Button(tr("open_settings")) { openURL(URL(string: UIApplication.openSettingsURLString)!) }.buttonStyle(.bordered)
                }
            } else {
                CameraView(ready: access == .authorized, onCode: onCode)
                    .aspectRatio(1, contentMode: .fit)
                    .background(.black)
                    .overlay { RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.8), lineWidth: 3).padding(36) }
                    .clipShape(.rect(cornerRadius: 28))
                    .accessibilityHidden(true)
            }
        }
        .task {
            if access == .notDetermined { access = await AVCaptureDevice.requestAccess(for: .video) ? .authorized : .denied }
        }
    }
}

private struct CameraView: UIViewRepresentable {
    var ready: Bool
    var onCode: (String) -> Void

    func makeUIView(context: Context) -> Preview { Preview(onCode: onCode) }

    func updateUIView(_ view: Preview, context: Context) { if ready { view.start() } }

    static func dismantleUIView(_ view: Preview, coordinator: ()) { view.stop() }

    final class Preview: UIView, AVCaptureMetadataOutputObjectsDelegate {
        private let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "camera")
        private let onCode: (String) -> Void
        private var last: String?

        override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        init(onCode: @escaping (String) -> Void) {
            self.onCode = onCode
            super.init(frame: .zero)
            let preview = layer as! AVCaptureVideoPreviewLayer
            preview.session = session
            preview.videoGravity = .resizeAspectFill
        }

        required init?(coder: NSCoder) { fatalError("not from a storyboard") }

        /// No camera (a simulator): the preview stays black.
        func start() {
            guard session.inputs.isEmpty, let camera = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
            let output = AVCaptureMetadataOutput()
            session.addInput(input)
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            queue.async { [session] in session.startRunning() }
        }

        func stop() { queue.async { [session] in session.stopRunning() } }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue, text != last else { return }
            last = text
            onCode(text)
        }
    }
}
