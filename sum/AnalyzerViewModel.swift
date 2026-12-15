import SwiftUI
import UIKit

struct Analysis {
    enum Kind {
        case human
        case aiVocal
        case aiInstrumental
        case unknown(String)
    }

    let kind: Kind
    let aiScore: Double
    let vocalAI: Double?
    let instrumentalAI: Double?
    let vocalShare: Double?

    init(_ r: ModulateResponse) {
        switch r.primary_verdict {
        case "not-ai-music": kind = .human
        case "ai-vocal-music": kind = .aiVocal
        case "ai-instrumental": kind = .aiInstrumental
        default: kind = .unknown(r.primary_verdict)
        }
        vocalAI = r.vocal_ai_percentage
        instrumentalAI = r.instrumental_ai_percentage
        vocalShare = r.vocal_percentage
        let best = max(r.vocal_ai_percentage ?? 0, r.instrumental_ai_percentage ?? 0)
        aiScore = min(100, max(0, best))
    }

    var title: String {
        switch kind {
        case .human: return "Скорее всего, человек"
        case .aiVocal, .aiInstrumental: return "Похоже на нейросеть"
        case .unknown: return "Результат неясен"
        }
    }

    var subtitle: String {
        switch kind {
        case .human: return "Признаков ИИ в записи не найдено"
        case .aiVocal: return "Вокал, скорее всего, сгенерирован ИИ"
        case .aiInstrumental: return "Музыка без вокала, скорее всего, сгенерирована ИИ"
        case .unknown(let text): return text
        }
    }

    var icon: String {
        switch kind {
        case .human: return "person.fill"
        case .aiVocal, .aiInstrumental: return "cpu"
        case .unknown: return "questionmark.circle"
        }
    }

    var color: Color {
        switch kind {
        case .human: return Color.green
        case .aiVocal, .aiInstrumental: return Color(red: 1.0, green: 0.35, blue: 0.4)
        case .unknown: return Color.yellow
        }
    }
}

final class AnalyzerViewModel: ObservableObject {
    enum Phase {
        case idle
        case recording
        case analyzing
        case result(Analysis)
        case failed(String)
    }

    @Published var phase: Phase = .idle
    @Published var source: RecordSource = .otherDevice
    let recorder = AudioRecorder()
    private var currentKey = ""

    init() {
        recorder.onFinish = { [weak self] url, seconds in
            self?.recordingFinished(url: url, seconds: seconds)
        }
    }

    func start(key: String) {
        currentKey = key
        recorder.requestPermission { [weak self] granted in
            guard let self = self else { return }
            guard granted else {
                self.phase = .failed("Нет доступа к микрофону. Разрешите его: Настройки → Кто поёт → Микрофон.")
                return
            }
            do {
                try self.recorder.start(source: self.source)
                self.phase = .recording
            } catch {
                self.phase = .failed("Не удалось начать запись: \(error.localizedDescription)")
            }
        }
    }

    func stopRecording() {
        recorder.stop()
    }

    func reset() {
        phase = .idle
    }

    func analyzeImported(url: URL, key: String) {
        currentKey = key
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
            let dest = FileManager.default.temporaryDirectory.appendingPathComponent("import.\(ext)")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: url, to: dest)
            let attrs = try FileManager.default.attributesOfItem(atPath: dest.path)
            let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
            if size > 95_000_000 {
                phase = .failed(AnalysisError.tooLarge.localizedDescription)
                return
            }
            analyze(fileURL: dest)
        } catch {
            phase = .failed("Не удалось открыть файл: \(error.localizedDescription)")
        }
    }

    private func recordingFinished(url: URL?, seconds: Double) {
        guard let url = url, seconds >= 5 else {
            phase = .failed("Запись слишком короткая. Нужно хотя бы 5 секунд.")
            return
        }
        analyze(fileURL: url)
    }

    private func analyze(fileURL: URL) {
        let key = currentKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            phase = .failed(AnalysisError.noKey.localizedDescription)
            return
        }
        phase = .analyzing
        let bg = UIApplication.shared.beginBackgroundTask(withName: "analyze", expirationHandler: nil)
        Task {
            let newPhase: Phase
            do {
                let response = try await ModulateClient.analyze(fileURL: fileURL, apiKey: key)
                newPhase = .result(Analysis(response))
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
