import SwiftUI
import AVFoundation
import UIKit

struct SongResult {
    let artist: String
    let title: String
    let album: String
    let year: String
    let link: URL?
}

enum RecognizeError: LocalizedError {
    case noToken
    case badToken
    case limit
    case tooBig
    case server(String)
    case network(String)
    case notFound

    var errorDescription: String? {
        switch self {
        case .noToken: return "Введите ключ AudD в настройках (значок шестерёнки)."
        case .badToken: return "Ключ AudD не подходит. Проверьте его в настройках."
        case .limit: return "Лимит запросов исчерпан. Подождите до завтра или получите свой ключ на dashboard.audd.io."
        case .tooBig: return "Запись слишком большая."
        case .server(let text): return "Сервис ответил ошибкой: \(text)"
        case .network(let text): return "Нет связи с сервисом: \(text)"
        case .notFound: return "Песня не найдена."
        }
    }
}

private extension Data {
    mutating func songAppend(_ s: String) {
        if let d = s.data(using: .utf8) { append(d) }
    }
}

enum AuddClient {
    static func recognize(fileURL: URL, token: String) async throws -> SongResult {
        let boundary = "Boundary-" + UUID().uuidString
        let fileData = try Data(contentsOf: fileURL)

        var body = Data()
        body.songAppend("--\(boundary)\r\n")
        body.songAppend("Content-Disposition: form-data; name=\"api_token\"\r\n\r\n")
        body.songAppend("\(token)\r\n")
        body.songAppend("--\(boundary)\r\n")
        body.songAppend("Content-Disposition: form-data; name=\"file\"; filename=\"record.wav\"\r\n")
        body.songAppend("Content-Type: audio/wav\r\n\r\n")
        body.append(fileData)
        body.songAppend("\r\n--\(boundary)--\r\n")

        guard let url = URL(string: "https://api.audd.io/") else {
            throw RecognizeError.server("неверный адрес")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let reply: (Data, URLResponse)
        do {
            reply = try await URLSession.shared.upload(for: request, from: body)
        } catch {
            throw RecognizeError.network(error.localizedDescription)
        }
        if let http = reply.1 as? HTTPURLResponse, http.statusCode >= 500 {
            throw RecognizeError.server("код \(http.statusCode)")
        }

        guard let json = (try? JSONSerialization.jsonObject(with: reply.0)) as? [String: Any] else {
            throw RecognizeError.server("непонятный ответ")
        }

        if (json["status"] as? String) == "error" {
            let err = json["error"] as? [String: Any]
            let code = (err?["error_code"] as? Int) ?? 0
            let message = (err?["error_message"] as? String) ?? "неизвестная ошибка"
            switch code {
            case 900: throw RecognizeError.badToken
            case 901: throw RecognizeError.limit
            case 400: throw RecognizeError.tooBig
            case 300: throw RecognizeError.notFound
            default: throw RecognizeError.server(message)
            }
        }

        guard let found = json["result"] as? [String: Any] else {
            throw RecognizeError.notFound
        }
        let title = (found["title"] as? String) ?? ""
        let artist = (found["artist"] as? String) ?? ""
        if title.isEmpty && artist.isEmpty {
            throw RecognizeError.notFound
        }
        let album = (found["album"] as? String) ?? ""
        let date = (found["release_date"] as? String) ?? ""
        let link = (found["song_link"] as? String).flatMap { URL(string: $0) }
        return SongResult(artist: artist, title: title, album: album, year: String(date.prefix(4)), link: link)
    }
}

final class SongRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
    @Published var level: Double = 0
    @Published var elapsed: Double = 0
    let duration: Double = 12

    var onFinish: ((URL?) -> Void)?
    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("song.wav")

    func requestPermission(_ completion: @escaping (Bool) -> Void) {
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    func start() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker])
        try session.setActive(true)
        try? FileManager.default.removeItem(at: fileURL)
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 44100.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        let r = try AVAudioRecorder(url: fileURL, settings: settings)
        r.delegate = self
        r.isMeteringEnabled = true
        guard r.record(forDuration: duration) else {
            throw NSError(domain: "song", code: 1, userInfo: [NSLocalizedDescriptionKey: "микрофон занят"])
        }
        recorder = r
        elapsed = 0
        level = 0
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func tick() {
        guard let r = recorder else { return }
        r.updateMeters()
        let p = Double(r.averagePower(forChannel: 0))
        level = max(0, min(1, (p + 55) / 55))
        elapsed = min(duration, r.currentTime)
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        recorder?.delegate = nil
        recorder?.stop()
        recorder = nil
        level = 0
    }

    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.timer?.invalidate()
            self.timer = nil
            self.recorder = nil
            self.level = 0
            self.onFinish?(flag ? self.fileURL : nil)
        }
    }
}

final class SongViewModel: ObservableObject {
    enum Phase {
        case idle
        case listening
        case searching
        case found(SongResult)
        case notFound
        case failed(String)
    }

    @Published var phase: Phase = .idle
    let recorder = SongRecorder()
    private var token = ""

    init() {
        recorder.onFinish = { [weak self] url in
            self?.recorded(url: url)
        }
    }

    func start(token: String) {
        let clean = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            phase = .failed(RecognizeError.noToken.localizedDescription)
            return
        }
        self.token = clean
        recorder.requestPermission { [weak self] granted in
            guard let self = self else { return }
            guard granted else {
                self.phase = .failed("Нет доступа к микрофону. Разрешите его: Настройки → Что играет → Микрофон.")
                return
            }
            do {
                try self.recorder.start()
                self.phase = .listening
            } catch {
                self.phase = .failed("Не удалось начать запись: \(error.localizedDescription)")
            }
        }
    }

    func cancel() {
        recorder.cancel()
        phase = .idle
    }

    func reset() {
        phase = .idle
    }

    private func recorded(url: URL?) {
        guard let url = url else {
            phase = .failed("Запись не получилась. Попробуйте ещё раз.")
            return
        }
        phase = .searching
        let tokenCopy = token
        let bg = UIApplication.shared.beginBackgroundTask(withName: "recognize", expirationHandler: nil)
        Task {
            let newPhase: Phase
            do {
                let song = try await AuddClient.recognize(fileURL: url, token: tokenCopy)
                newPhase = .found(song)
            } catch RecognizeError.notFound {
                newPhase = .notFound
            } catch {
                newPhase = .failed(error.localizedDescription)
            }
            await MainActor.run {
                self.phase = newPhase
                UIApplication.shared.endBackgroundTask(bg)
            }
        }
    }
}
