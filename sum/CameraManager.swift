import AVFoundation
import SwiftUI

struct DetectedColor: Equatable {
    var r: Double = 128
    var g: Double = 128
    var b: Double = 128

    var hex: String {
        String(format: "#%02X%02X%02X", Int(r.rounded()), Int(g.rounded()), Int(b.rounded()))
    }
    var name: String { ColorNamer.name(r: r, g: g, b: b) }
    var swiftUIColor: Color { Color(red: r / 255, green: g / 255, blue: b / 255) }
    var rgbText: String {
        "R \(Int(r.rounded()))   G \(Int(g.rounded()))   B \(Int(b.rounded()))"
    }
}

enum CameraAccess {
    case unknown, granted, denied
}

final class CameraManager: NSObject, ObservableObject {
    @Published var color = DetectedColor()
    @Published var access: CameraAccess = .unknown
    @Published var isFrozen = false
    @Published var torchOn = false
    @Published var hasTorch = false

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "camera.session")
    private let sampleQueue = DispatchQueue(label: "camera.samples")
    private var device: AVCaptureDevice?
    private var configured = false
    private var frozen = false
    private var smoothed: (Double, Double, Double)?

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            access = .granted
            run()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    self.access = granted ? .granted : .denied
                    if granted { self.run() }
                }
            }
        default:
            access = .denied
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
        if torchOn { setTorch(false) }
    }

    func toggleFreeze() {
        isFrozen.toggle()
        let value = isFrozen
        sampleQueue.async {
            self.frozen = value
            if !value { self.smoothed = nil }
        }
    }

    func toggleTorch() {
        setTorch(!torchOn)
    }

    private func setTorch(_ on: Bool) {
        guard let device = device, device.hasTorch else { return }
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                device.torchMode = on ? .on : .off
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.torchOn = on }
            } catch {
            }
        }
    }

    private func run() {
        sessionQueue.async {
            if !self.configured { self.configure() }
            if self.configured && !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    private func configure() {
        session.beginConfiguration()
        if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        }
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: sampleQueue)
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            return
        }
        session.addOutput(output)
        session.commitConfiguration()

        device = camera
        configured = true
        let torchAvailable = camera.hasTorch
        DispatchQueue.main.async { self.hasTorch = torchAvailable }
    }
}

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        if frozen { return }
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }

        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let side = 32
        let startX = width / 2 - side / 2
        let startY = height / 2 - side / 2
        let pixels = base.assumingMemoryBound(to: UInt8.self)

        var sumR = 0
        var sumG = 0
        var sumB = 0
        for y in startY..<(startY + side) {
            let row = pixels + y * stride
            for x in startX..<(startX + side) {
                let p = row + x * 4
                sumB += Int(p[0])
                sumG += Int(p[1])
                sumR += Int(p[2])
            }
        }
        let count = Double(side * side)
        var r = Double(sumR) / count
        var g = Double(sumG) / count
        var b = Double(sumB) / count

        if let s = smoothed {
            r = s.0 + (r - s.0) * 0.35
            g = s.1 + (g - s.1) * 0.35
            b = s.2 + (b - s.2) * 0.35
        }
        smoothed = (r, g, b)

        let detected = DetectedColor(r: r, g: g, b: b)
        DispatchQueue.main.async { self.color = detected }
    }
}
