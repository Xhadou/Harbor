@preconcurrency import AVFoundation
import HarborKit
import SwiftUI

/// The camera, as far as it reads codes. Nothing is recorded or kept.
@MainActor
@Observable
final class CodeCamera {
    enum State { case asks, runs, refused }
    private(set) var state = State.asks
    @ObservationIgnored let eye = CodeEye()

    /// Asks for the camera the first time, and starts it.
    func open(_ saw: @escaping @MainActor @Sendable (String) -> Void) async {
        if let stands = Self.standsIn { return await stands.play(self, saw) }
        guard await AVCaptureDevice.requestAccess(for: .video), await eye.begin({ text in Task { @MainActor in saw(text) } }) else { return state = .refused }
        state = .runs
    }

    func run(_ on: Bool) { eye.run(on) }

    /// In a test run, what the camera sees (`HARBOR_DEV_SCAN`, set apart by blanks, one after the other), or "refused".
    /// The simulator has no camera.
    private static var standsIn: StandIn? { HarborEnvironment.current["HARBOR_DEV_SCAN"].map { StandIn(sees: $0.split(separator: " ").map(String.init)) } }
    private struct StandIn {
        let sees: [String]
        @MainActor func play(_ c: CodeCamera, _ saw: @MainActor (String) -> Void) async {
            c.state = sees.first == "refused" ? .refused : .runs
            for text in sees where c.state == .runs {
                guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
                saw(text)
            }
        }
    }
}

/// The camera's session. All of it on a queue of its own: starting it takes long, and holds up whoever asks for it.
nonisolated final class CodeEye: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "harbor.codes", qos: .userInitiated)
    private var saw: (@Sendable (String) -> Void)?
    private var last: (text: String, at: ContinuousClock.Instant)?

    /// False where there is no camera to be had.
    func begin(_ saw: @escaping @Sendable (String) -> Void) async -> Bool {
        await withCheckedContinuation { done in queue.async { done.resume(returning: self.opens(saw)) } }
    }

    private func opens(_ saw: @escaping @Sendable (String) -> Void) -> Bool {
        self.saw = saw
        if session.inputs.isEmpty {
            let output = AVCaptureMetadataOutput()
            guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input), session.canAddOutput(output) else { return false }
            session.beginConfiguration()
            session.addInput(input)
            session.addOutput(output)
            // Only known once it is part of the session.
            let reads = output.availableMetadataObjectTypes.contains(.qr)
            if reads { output.setMetadataObjectsDelegate(self, queue: queue); output.metadataObjectTypes = [.qr] }
            session.commitConfiguration()
            guard reads else { return false }
        }
        session.startRunning()
        return true
    }

    func run(_ on: Bool) {
        queue.async { [self] in
            guard !session.inputs.isEmpty, session.isRunning != on else { return }
            on ? session.startRunning() : session.stopRunning()
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        for case let o as AVMetadataMachineReadableCodeObject in objects {
            guard let text = o.stringValue else { continue }
            // The same one comes with every picture.
            if let last, last.text == text, last.at + .milliseconds(400) > .now { continue }
            last = (text, .now)
            saw?(text)
        }
    }
}

/// What the camera sees, over the whole of its place.
struct CameraPicture: UIViewRepresentable {
    let session: AVCaptureSession

    final class Picture: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> Picture {
        let v = Picture()
        v.preview.session = session
        v.preview.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ v: Picture, context: Context) {}
}
