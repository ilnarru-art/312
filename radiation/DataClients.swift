import SwiftUI
import UIKit
import MapKit
import CoreLocation

// MARK: - Источники данных

enum RadError: LocalizedError {
    case bad(String)

    var errorDescription: String? {
        switch self {
        case .bad(let text): return text
        }
    }
}

func parseDate(_ text: String?) -> Date? {
    guard let text = text else { return nil }
    let plain = ISO8601DateFormatter()
    if let d = plain.date(from: text) { return d }
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return fractional.date(from: text)
}

func asText(_ value: Any?) -> String? {
    if let s = value as? String { return s }
    if let n = value as? NSNumber { return n.stringValue }
    return nil
}

func asDouble(_ value: Any?) -> Double? {
    if let d = value as? Double { return d }
    if let n = value as? NSNumber { return n.doubleValue }
    if let s = value as? String { return Double(s) }
    return nil
}

enum BfSClient {
    // Государственные станции Германии (BfS ODL), последнее часовое значение
    static func fetch() async throws -> [RadPoint] {
        let text = "https://www.imis.bfs.de/ogc/opendata/ows?service=WFS&version=1.1.0&request=GetFeature&typeName=opendata:odlinfo_odl_1h_latest&outputFormat=application/json"
        guard let url = URL(string: text) else { throw RadError.bad("BfS: неверный адрес") }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        let reply: (Data, URLResponse)
        do {
            reply = try await URLSession.shared.data(for: request)
        } catch {
            throw RadError.bad("BfS: нет связи (\(error.localizedDescription))")
        }
        if let http = reply.1 as? HTTPURLResponse, http.statusCode != 200 {
            throw RadError.bad("BfS: ответ с кодом \(http.statusCode)")
        }
        guard let root = (try? JSONSerialization.jsonObject(with: reply.0)) as? [String: Any],
              let features = root["features"] as? [[String: Any]] else {
            throw RadError.bad("BfS: непонятный ответ")
        }
        var result: [RadPoint] = []
        for feature in features {
            guard let geometry = feature["geometry"] as? [String: Any],
                  let coords = geometry["coordinates"] as? [Any], coords.count >= 2,
                  let lon = asDouble(coords[0]), let lat = asDouble(coords[1]),
                  let props = feature["properties"] as? [String: Any] else { continue }
            if let status = asDouble(props["site_status"]), status != 1 { continue }
            guard let value = asDouble(props["value"]), value >= 0 else { continue }
            let key = asText(props["kenn"]) ?? asText(props["id"]) ?? UUID().uuidString
            let name = (props["name"] as? String) ?? "Станция BfS"
            let time = parseDate(props["end_measure"] as? String)
            result.append(RadPoint(
                id: "bfs-" + key,
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                usvh: value,
                source: "BfS, Германия",
                place: name,
                time: time,
                note: "Среднее за час. © Bundesamt für Strahlenschutz"
            ))
        }
        return result
    }
}

enum URadClient {
    // Отчёт о последнем запросе (для диагностики, показывается в строке статуса)
    static var lastReport = ""

    // Ищет в устройстве ключ с показаниями радиации (CPM)
    private static func cpmValue(_ d: [String: Any]) -> Double? {
        if let v = asDouble(d["last_cpm"]), v > 0 { return v }
        if let v = asDouble(d["cpm"]), v > 0 { return v }
        for (k, raw) in d {
            let name = k.lowercased()
            if name.hasPrefix("last_") && name.contains("cpm") {
                if let v = asDouble(raw), v > 0 { return v }
            }
        }
        return nil
    }

    // Датчики uRADMonitor по всему миру: один запрос возвращает все устройства с последними значениями
    static func fetch(userID: String, key: String) async throws -> [RadPoint] {
        guard let url = URL(string: "https://data.uradmonitor.com/api/v1/devices") else {
            throw RadError.bad("uRADMonitor: неверный адрес")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 90
        request.setValue(userID, forHTTPHeaderField: "X-User-id")
        request.setValue(key, forHTTPHeaderField: "X-User-hash")
        let reply: (Data, URLResponse)
        do {
            reply = try await URLSession.shared.data(for: request)
        } catch {
            throw RadError.bad("uRADMonitor: нет связи (\(error.localizedDescription))")
        }
        if let http = reply.1 as? HTTPURLResponse, http.statusCode != 200 {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw RadError.bad("uRADMonitor: ID или ключ не подошли (код \(http.statusCode))")
            }
            throw RadError.bad("uRADMonitor: ответ с кодом \(http.statusCode)")
        }
        let json = try? JSONSerialization.jsonObject(with: reply.0)
        var list: [[String: Any]] = []
        if let arr = json as? [[String: Any]] {
            list = arr
        } else if let dict = json as? [String: Any] {
            for (_, v) in dict {
                if let arr = v as? [[String: Any]], arr.count > list.count { list = arr }
            }
            if list.isEmpty {
                let snippet = String(decoding: reply.0.prefix(160), as: UTF8.self)
                throw RadError.bad("uRADMonitor: ответ без списка устройств: \(snippet)")
            }
        } else {
            let snippet = String(decoding: reply.0.prefix(160), as: UTF8.self)
            throw RadError.bad("uRADMonitor: непонятный ответ: \(snippet)")
        }

        let now = Date().timeIntervalSince1970
        var withCoords = 0
        var withCpm = 0
        var fresh = 0
        var result: [RadPoint] = []
        for d in list {
            guard let lat = asDouble(d["latitude"]), let lon = asDouble(d["longitude"]) else { continue }
            if lat == 0 && lon == 0 { continue }
            if abs(lat) > 90 || abs(lon) > 180 { continue }
            withCoords += 1
            guard let cpm = cpmValue(d) else { continue }
            withCpm += 1
            let last = asDouble(d["timelast"])
            if let t = last, now - t > 604_800 { continue }
            fresh += 1
            var factor = asDouble(d["factor"]) ?? 0
            if factor <= 0 || factor > 1 { factor = 1.0 / 175.0 }
            let usvh = cpm * factor
            if usvh < 0.005 || usvh > 100 { continue }
            let id = asText(d["id"]) ?? UUID().uuidString
            let city = (d["city"] as? String) ?? ""
            let country = (d["country"] as? String) ?? ""
            var place = "Датчик uRADMonitor"
            if !city.isEmpty || !country.isEmpty {
                place = [city, country].filter { !$0.isEmpty }.joined(separator: ", ")
            }
            var time: Date? = nil
            if let t = last { time = Date(timeIntervalSince1970: t) }
            result.append(RadPoint(
                id: "urad-" + id,
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                usvh: usvh,
                source: "uRADMonitor",
                place: place,
                time: time,
                note: "Датчик частного владельца, пересчёт из CPM приблизительный."
            ))
        }

        var report = "устройств в ответе: \(list.count), с координатами: \(withCoords), с CPM: \(withCpm), свежих: \(fresh)"
        if result.isEmpty, let first = list.first {
            let keys = first.keys.sorted().prefix(14).joined(separator: ", ")
            report += ". Поля: \(keys)"
        }
        lastReport = report
        return result
    }
}

enum SafecastClient {
    // Замеры волонтёров Safecast вокруг точки (радиус в метрах)
    static func fetch(center: CLLocationCoordinate2D, radius: Double) async throws -> [RadPoint] {
        var all: [RadPoint] = []
        for page in 1...3 {
            guard var comps = URLComponents(string: "https://api.safecast.org/measurements.json") else {
                throw RadError.bad("Safecast: неверный адрес")
            }
            comps.queryItems = [
                URLQueryItem(name: "latitude", value: String(center.latitude)),
                URLQueryItem(name: "longitude", value: String(center.longitude)),
                URLQueryItem(name: "distance", value: String(Int(radius))),
                URLQueryItem(name: "page", value: String(page))
            ]
            guard let url = comps.url else { break }
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            let reply: (Data, URLResponse)
            do {
                reply = try await URLSession.shared.data(for: request)
            } catch {
                if page == 1 { throw RadError.bad("Safecast: нет связи (\(error.localizedDescription))") }
                break
            }
            if let http = reply.1 as? HTTPURLResponse, http.statusCode != 200 {
                if page == 1 { throw RadError.bad("Safecast: ответ с кодом \(http.statusCode)") }
                break
            }
            guard let items = (try? JSONSerialization.jsonObject(with: reply.0)) as? [[String: Any]] else {
                if page == 1 { throw RadError.bad("Safecast: непонятный ответ") }
                break
            }
            if items.isEmpty { break }
            for item in items {
                guard let lat = asDouble(item["latitude"]), let lon = asDouble(item["longitude"]),
                      let raw = asDouble(item["value"]) else { continue }
                let unit = ((item["unit"] as? String) ?? "cpm").lowercased()
                let usvh: Double
                var note = ""
                if unit.contains("cpm") {
                    usvh = raw / 334.0
                    note = "Пересчёт из CPM (334 CPM ≈ 1 мкЗв/ч), приблизительно"
                } else if unit.contains("sv") {
                    usvh = raw
                } else {
                    continue
                }
                if usvh < 0 || usvh > 1000 { continue }
                let id = asText(item["id"]) ?? UUID().uuidString
                let place = (item["location_name"] as? String) ?? "Замер Safecast"
                all.append(RadPoint(
                    id: "sc-" + id,
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                    usvh: usvh,
                    source: "Safecast",
                    place: place,
                    time: parseDate(item["captured_at"] as? String),
                    note: note
                ))
            }
        }
        return all
    }
}

