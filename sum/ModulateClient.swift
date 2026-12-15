import Foundation

struct ModulateResponse: Decodable {
    let primary_verdict: String
    let vocal_ai_percentage: Double?
    let instrumental_ai_percentage: Double?
    let vocal_percentage: Double?
    let instrumental_percentage: Double?
    let silence_percentage: Double?
    let duration_s: Double?
}

enum AnalysisError: LocalizedError {
    case noKey, badKey, noCredits, tooLarge, badFile, server(Int), network(String), badAnswer

    var errorDescription: String? {
        switch self {
        case .noKey:
            return "Сначала вставьте ключ API в настройках (значок шестерёнки)."
        case .badKey:
            return "Сервис не принял ключ API. Проверьте, что он вставлен целиком."
        case .noCredits:
            return "Закончился лимит или кредиты на сервисе. Проверьте аккаунт Modulate."
        case .tooLarge:
            return "Файл слишком большой (максимум 100 МБ)."
        case .badFile:
            return "Сервис не смог прочитать запись. Попробуйте ещё раз."
        case .server(let code):
            return "Ошибка сервиса (код \(code)). Попробуйте позже."
        case .network(let text):
            return "Нет связи с сервисом: \(text)"
        case .badAnswer:
            return "Сервис вернул непонятный ответ."
        }
    }
}

enum ModulateClient {
    private static let endpoint = URL(string: "https://platform.modulate.ai/api/velma-2-ai-music-detection-batch")!

    static func analyze(fileURL: URL, apiKey: String) async throws -> ModulateResponse {
        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let fileData = try Data(contentsOf: fileURL)
        let ext = fileURL.pathExtension.isEmpty ? "m4a" : fileURL.pathExtension.lowercased()

        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"upload_file\"; filename=\"clip.\(ext)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType(ext))\r\n\r\n".utf8))
        body.append(fileData)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.upload(for: request, from: body)
        } catch {
            throw AnalysisError.network(error.localizedDescription)
        }
        let data = result.0
        guard let http = result.1 as? HTTPURLResponse else { throw AnalysisError.badAnswer }

        switch http.statusCode {
        case 200...299:
            do {
                return try JSONDecoder().decode(ModulateResponse.self, from: data)
            } catch {
                throw AnalysisError.badAnswer
            }
        case 401, 403:
            throw AnalysisError.badKey
        case 402, 429:
            throw AnalysisError.noCredits
        case 413:
            throw AnalysisError.tooLarge
        case 400, 422:
            throw AnalysisError.badFile
        default:
            throw AnalysisError.server(http.statusCode)
        }
    }

    private static func mimeType(_ ext: String) -> String {
        switch ext {
        case "m4a", "mp4": return "audio/mp4"
        case "mp3": return "audio/mpeg"
        case "wav": return "audio/wav"
        case "flac": return "audio/flac"
        case "aac": return "audio/aac"
        case "ogg", "opus": return "audio/ogg"
        default: return "application/octet-stream"
        }
    }
}
