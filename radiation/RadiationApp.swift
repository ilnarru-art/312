import SwiftUI
import UIKit
import MapKit
import CoreLocation

@main
struct RadiationApp: App {
    var body: some Scene {
        WindowGroup {
            MapScreen()
        }
    }
}

// MARK: - Модель

enum RadLevel {
    case normal, raised, high, danger

    init(_ value: Double) {
        if value < 0.3 {
            self = .normal
        } else if value < 0.6 {
            self = .raised
        } else if value < 1.2 {
            self = .high
        } else {
            self = .danger
        }
    }

    var title: String {
        switch self {
        case .normal: return "Норма"
        case .raised: return "Немного выше обычного"
        case .high: return "Повышенный"
        case .danger: return "Высокий"
        }
    }

    var color: Color {
        switch self {
        case .normal: return Color(red: 0.25, green: 0.85, blue: 0.45)
        case .raised: return Color(red: 1.0, green: 0.85, blue: 0.2)
        case .high: return Color(red: 1.0, green: 0.55, blue: 0.15)
        case .danger: return Color(red: 1.0, green: 0.25, blue: 0.25)
        }
    }

    var uiColor: UIColor {
        switch self {
        case .normal: return UIColor(red: 0.25, green: 0.85, blue: 0.45, alpha: 1.0)
        case .raised: return UIColor(red: 1.0, green: 0.85, blue: 0.2, alpha: 1.0)
        case .high: return UIColor(red: 1.0, green: 0.55, blue: 0.15, alpha: 1.0)
        case .danger: return UIColor(red: 1.0, green: 0.25, blue: 0.25, alpha: 1.0)
        }
    }
}

struct RadPoint: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let usvh: Double
    let source: String
    let place: String
    let time: Date?
    let note: String

    var level: RadLevel { RadLevel(usvh) }

    var shortValue: String {
        if usvh < 1.0 {
            return String(format: "%.2f", usvh)
        }
        return String(format: "%.1f", usvh)
    }
}

// MARK: - Источники данных

enum RadError: LocalizedError {
    case bad(String)

    var errorDescription: String? {
        switch self {
        case .bad(let text): return text
        }
    }
}

private func parseDate(_ text: String?) -> Date? {
    guard let text = text else { return nil }
    let plain = ISO8601DateFormatter()
    if let d = plain.date(from: text) { return d }
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return fractional.date(from: text)
}

private func asText(_ value: Any?) -> String? {
    if let s = value as? String { return s }
    if let n = value as? NSNumber { return n.stringValue }
    return nil
}

private func asDouble(_ value: Any?) -> Double? {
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

// MARK: - Состояние

@MainActor
final class RadViewModel: ObservableObject {
    @Published var bfs: [RadPoint] = []
    @Published var safecast: [RadPoint] = []
    @Published var status = "Загружаю станции BfS…"
    @Published var loading = false

    func loadBfS() async {
        loading = true
        status = "Загружаю станции BfS…"
        do {
            let list = try await BfSClient.fetch()
            bfs = list
            status = "Станции Германии (BfS): \(list.count). В других странах нажмите «Замеры Safecast»."
        } catch {
            status = error.localizedDescription
        }
        loading = false
    }

    func loadSafecast(center: CLLocationCoordinate2D, radius: Double) async {
        loading = true
        status = "Ищу замеры Safecast…"
        do {
            let list = try await SafecastClient.fetch(center: center, radius: radius)
            var known = Set(safecast.map { $0.id })
            for p in list {
                if !known.contains(p.id) {
                    safecast.append(p)
                    known.insert(p.id)
                }
            }
            if list.isEmpty {
                status = "Safecast: рядом замеров не найдено."
            } else {
                status = "Safecast: найдено замеров: \(list.count)."
            }
        } catch {
            status = error.localizedDescription
        }
        loading = false
    }

    // Точки в видимой области; в каждой ячейке показывается максимум
    func visible(in region: MKCoordinateRegion) -> [RadPoint] {
        let spanLat = region.span.latitudeDelta
        let spanLon = region.span.longitudeDelta
        guard spanLat.isFinite, spanLon.isFinite, spanLat > 0, spanLon > 0 else { return [] }
        let minLat = region.center.latitude - spanLat / 2.0
        let maxLat = region.center.latitude + spanLat / 2.0
        let minLon = region.center.longitude - spanLon / 2.0
        let maxLon = region.center.longitude + spanLon / 2.0
        let cellLat = max(spanLat / 14.0, 0.00005)
        let cellLon = max(spanLon / 8.0, 0.00005)
        var best: [String: RadPoint] = [:]
        for p in bfs + safecast {
            let lat = p.coordinate.latitude
            let lon = p.coordinate.longitude
            if lat < minLat || lat > maxLat || lon < minLon || lon > maxLon { continue }
            let ix = Int(((lon - minLon) / cellLon).rounded(.down))
            let iy = Int(((lat - minLat) / cellLat).rounded(.down))
            let key = "\(ix)_\(iy)"
            if let current = best[key], current.usvh >= p.usvh { continue }
            best[key] = p
        }
        return Array(best.values)
    }
}

final class LocationHelper: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var location: CLLocationCoordinate2D?
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func request() {
        manager.requestWhenInUseAuthorization()
        manager.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let last = locations.last {
            location = last.coordinate
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            manager.requestLocation()
        }
    }
}

// MARK: - Карта (подложка OpenStreetMap)

final class RadAnnotation: NSObject, MKAnnotation {
    let point: RadPoint
    var coordinate: CLLocationCoordinate2D { point.coordinate }

    init(point: RadPoint) {
        self.point = point
    }
}

final class OSMTileOverlay: MKTileOverlay {
    init() {
        super.init(urlTemplate: "https://tile.openstreetmap.org/{z}/{x}/{y}.png")
        canReplaceMapContent = true
        maximumZ = 19
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let text = "https://tile.openstreetmap.org/\(path.z)/\(path.x)/\(path.y).png"
        guard let url = URL(string: text) else {
            result(nil, nil)
            return
        }
        var request = URLRequest(url: url)
        request.setValue("RadiationMap/1.0 (personal iOS app)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, _, error in
            result(data, error)
        }.resume()
    }
}

struct RadMapView: UIViewRepresentable {
    @Binding var region: MKCoordinateRegion
    let points: [RadPoint]
    let selectedID: String?
    let onSelect: (RadPoint?) -> Void

    static func markerImage(point: RadPoint, selected: Bool) -> UIImage {
        let size: CGFloat = selected ? 40 : 32
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { ctx in
            let rect = CGRect(x: 2, y: 2, width: size - 4, height: size - 4)
            point.level.uiColor.setFill()
            ctx.cgContext.fillEllipse(in: rect)
            UIColor.white.setStroke()
            ctx.cgContext.setLineWidth(selected ? 3 : 1.5)
            ctx.cgContext.strokeEllipse(in: rect)
            let text = point.shortValue as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 10),
                .foregroundColor: UIColor(white: 0.1, alpha: 0.9)
            ]
            let textSize = text.size(withAttributes: attrs)
            text.draw(
                at: CGPoint(x: (size - textSize.width) / 2.0, y: (size - textSize.height) / 2.0),
                withAttributes: attrs
            )
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsUserLocation = true
        map.addOverlay(OSMTileOverlay(), level: .aboveLabels)
        map.setRegion(region, animated: false)
        return map
    }

    private func regionDiffers(_ a: MKCoordinateRegion, _ b: MKCoordinateRegion) -> Bool {
        let tolLat = max(a.span.latitudeDelta, 0.000001) * 0.02
        let tolLon = max(a.span.longitudeDelta, 0.000001) * 0.02
        if abs(a.center.latitude - b.center.latitude) > tolLat { return true }
        if abs(a.center.longitude - b.center.longitude) > tolLon { return true }
        if abs(a.span.latitudeDelta - b.span.latitudeDelta) > tolLat { return true }
        if abs(a.span.longitudeDelta - b.span.longitudeDelta) > tolLon { return true }
        return false
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.parent = self

        if region.span.latitudeDelta.isFinite, region.span.longitudeDelta.isFinite,
           region.span.latitudeDelta > 0, region.span.longitudeDelta > 0,
           regionDiffers(map.region, region) {
            map.setRegion(region, animated: true)
        }

        let desired = Dictionary(points.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var existing: [String: RadAnnotation] = [:]
        for a in map.annotations {
            if let r = a as? RadAnnotation {
                existing[r.point.id] = r
            }
        }
        var toRemove: [RadAnnotation] = []
        for (id, ann) in existing where desired[id] == nil {
            toRemove.append(ann)
        }
        if !toRemove.isEmpty {
            map.removeAnnotations(toRemove)
        }
        var toAdd: [RadAnnotation] = []
        for (id, p) in desired where existing[id] == nil {
            toAdd.append(RadAnnotation(point: p))
        }
        if !toAdd.isEmpty {
            map.addAnnotations(toAdd)
        }
        for (id, ann) in existing where desired[id] != nil {
            if let view = map.view(for: ann) {
                view.image = RadMapView.markerImage(point: ann.point, selected: id == selectedID)
            }
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: RadMapView

        init(_ parent: RadMapView) {
            self.parent = parent
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tile = overlay as? MKTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tile)
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let ann = annotation as? RadAnnotation else { return nil }
            let identifier = "rad"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
                ?? MKAnnotationView(annotation: ann, reuseIdentifier: identifier)
            view.annotation = ann
            view.canShowCallout = false
            view.image = RadMapView.markerImage(point: ann.point, selected: ann.point.id == parent.sel
