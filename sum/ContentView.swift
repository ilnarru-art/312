import SwiftUI
import AVFoundation
import UIKit

struct ContentView: View {
    @StateObject private var camera = CameraManager()
    @Environment(\.scenePhase) private var scenePhase
    @State private var copied = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            content
        }
        .preferredColorScheme(.dark)
        .onAppear { camera.start() }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                camera.start()
            } else if phase == .background {
                camera.stop()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch camera.access {
        case .granted:
            ZStack {
                CameraPreview(session: camera.session).ignoresSafeArea()
                Reticle()
                VStack {
                    if camera.isFrozen {
                        Label("Заморожено", systemImage: "pause.fill")
                            .font(.footnote.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.top, 8)
                    }
                    Spacer()
                    infoCard
                }
            }
        case .denied:
            deniedView
        case .unknown:
            ProgressView().tint(.white)
        }
    }

    private var infoCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(camera.color.swiftUIColor)
                    .frame(width: 78, height: 78)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.6), lineWidth: 2)
                    )
                VStack(alignment: .leading, spacing: 4) {
                    Text(camera.color.name)
                        .font(.title2.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(camera.color.hex)
                        .font(.system(.title3, design: .monospaced))
                    Text(camera.color.rgbText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                actionButton(camera.isFrozen ? "Пуск" : "Стоп",
                             camera.isFrozen ? "play.fill" : "pause.fill",
                             camera.isFrozen) {
                    camera.toggleFreeze()
                }
                actionButton(copied ? "Скопировано" : "Копировать",
                             copied ? "checkmark" : "doc.on.doc",
                             copied) {
                    UIPasteboard.general.string = camera.color.hex
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                }
                if camera.hasTorch {
                    actionButton("Фонарик",
                                 camera.torchOn ? "flashlight.on.fill" : "flashlight.off.fill",
                                 camera.torchOn) {
                        camera.toggleTorch()
                    }
                }
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func actionButton(_ title: String, _ icon: String, _ active: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 20, weight: .semibold))
                Text(title).font(.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(active ? Color.accentColor.opacity(0.3) : Color.white.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var deniedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill")
                .font(.system(size: 48))
            Text("Нет доступа к камере")
                .font(.title2.bold())
            Text("Разрешите доступ в настройках, чтобы приложение могло определять цвет.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Открыть настройки") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(32)
    }
}

struct Reticle: View {
    var body: some View {
        ZStack {
            Circle().stroke(Color.black.opacity(0.45), lineWidth: 6)
                .frame(width: 64, height: 64)
            Circle().stroke(Color.white, lineWidth: 3)
                .frame(width: 64, height: 64)
            Circle().fill(Color.black.opacity(0.5))
                .frame(width: 8, height: 8)
            Circle().fill(Color.white)
                .frame(width: 5, height: 5)
        }
        .allowsHitTesting(false)
    }
}

final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}
