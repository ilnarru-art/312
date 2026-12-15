import AVFoundation
import SwiftUI

enum RecordSource: String, CaseIterable, Identifiable {
    case otherDevice = "Другое устройство"
    case thisPhone = "Этот iPhone"

    var id: String { rawValue }

    var tip: String {
        switch self {
        case .otherDevice:
            return "Поднесите iPhone к колонке, телевизору или другому телефону, где играет песня, и нажмите кнопку."
        case .thisPhone:
            return "Нажмите кнопку, сверните приложение, включите песню в Spotify, Apple Music или YouTube и вернитесь через 30 секунд. Звук должен идти из динамика iPhone, не из наушников."
        }
    }
}

enum RecorderError: LocalizedError {
    case cannotStart
    var errorDescription: String? { "Не удалось начать запись." }
}

final class AudioRecorder: NSObject, ObservableObject {
    @Published var isRecording = false
    @Published var elapsed: Double = 0
    @Published var levels: [CGFloat] = Array(repeating: 0.05, count: 40)

    let maxSeconds: Double = 30
    var onFinish: ((URL?, Double) -> Void)?

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var fileURL: URL?

    func requestPermission(_ completion: @escaping (Bool) -> Void) {
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    func start(source: RecordSource) throws {
        let session = AVAudioSession.sharedInstance()
        var options: AVAudioSession.CategoryOptions = [.defaultToSpeaker]
        if source == .thisPhone { options.insert(.mixWithOthers) }
        try session.setCategory(.playAndRecord, mode: .measurement, options: options)
        try session.setActive(true)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("clip.m4a")
        try? FileManager.default.removeItem(at: url)

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            AVEncoderBitRateKey: 128000
        ]
        let rec = try AVAudioRecorder(url: url, settings: settings)
        rec.isMeteringEnabled = true
        guard rec.record() else { throw RecorderError.cannotStart }

        recorder = rec
        fileURL = url
        elapsed = 0
        levels = Array(repeating: 0.05, count: 40)
        isRecording = true

        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func tick() {
        guard let rec = recorder, rec.isRecording else { return }
        rec.updateMeters()
        let power = rec.averagePower(forChannel: 0)
        let level = CGFloat(max(0, min(1, (power + 55) / 55)))
        levels.removeFirst()
        levels.append(level)
        elapsed = rec.currentTime
        if elapsed >= maxSeconds { stop() }
    }

    func stop() {
        guard isRecording else { return }
        timer?.invalidate()
        timer = nil
        let seconds = recorder?.currentTime ?? elapsed
        recorder?.stop()
        recorder = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        onFinish?(fileURL, seconds)
    }
}
