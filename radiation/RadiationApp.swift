import SwiftUI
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

// MARK: - Экран

struct MapScreen: View {
    @StateObject private var vm = RadViewModel()
    @StateObject private var loc = LocationHelper()
    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 51.2, longitude: 10.4),
        span: MKCoordinateSpan(latitudeDelta: 9, longitudeDelta: 9)
    )
    @State private var selected: RadPoint?
    @State private var showInfo = false

    private var searchRadius: Double {
        let meters = region.span.latitudeDelta * 111_000.0 / 2.0
        return min(max(meters, 1000.0), 50_000.0)
    }

    var body: some View {
        ZStack {
            Map(coordinateRegion: $region, showsUserLocation: true, annotationItems: vm.visible(in: region)) { p in
                MapAnnotation(coordinate: p.coordinate) {
                    RadMarker(point: p, isSelected: selected?.id == p.id)
                        .onTapGesture { selected = p }
                }
            }
            .ignoresSafeArea()

            VStack(spacing: 10) {
                topCard
                Spacer()
                if let s = selected {
                    DetailCard(point: s) { selected = nil }
                }
                bottomBar
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .task { await vm.loadBfS() }
        .onReceive(loc.$location) { coordinate in
            if let c = coordinate {
                withAnimation {
                    region = MKCoordinateRegion(
                        center: c,
                        span: MKCoordinateSpan(latitudeDelta: 1.0, longitudeDelta: 1.0)
                    )
                }
            }
        }
        .sheet(isPresented: $showInfo) {
            InfoSheet()
        }
    }

    private var topCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.title3)
                .foregroundColor(Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Радиация на карте")
                    .font(.headline)
                Text(vm.status)
                    .font(.caption)
                    .foregroundColor(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if vm.loading {
                ProgressView()
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                LegendItem(color: RadLevel.normal.color, text: "< 0.3")
                LegendItem(color: RadLevel.raised.color, text: "0.3–0.6")
                LegendItem(color: RadLevel.high.color, text: "0.6–1.2")
                LegendItem(color: RadLevel.danger.color, text: "> 1.2")
                Text("мкЗв/ч")
                    .font(.caption2)
                    .foregroundColor(Color.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())

            HStack(spacing: 10) {
                Button {
                    loc.request()
                } label: {
                    Image(systemName: "location.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 46, height: 46)
                        .background(.ultraThinMaterial, in: Circle())
                }
                Button {
                    Task { await vm.loadSafecast(center: region.center, radius: searchRadius) }
                } label: {
                    Label("Замеры Safecast здесь", systemImage: "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .frame(height: 46)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                Button {
                    showInfo = true
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 46, height: 46)
                        .background(.ultraThinMaterial, in: Circle())
                }
            }
        }
    }
}

struct LegendItem: View {
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 11, height: 11)
            Text(text)
                .font(.caption2.weight(.semibold))
        }
    }
}

struct RadMarker: View {
    let point: RadPoint
    let isSelected: Bool

    var body: some View {
        let size: CGFloat = isSelected ? 38 : 30
        ZStack {
            Circle()
                .fill(point.level.color)
                .frame(width: size, height: size)
                .overlay(Circle().stroke(Color.white, lineWidth: isSelected ? 3 : 1.5))
                .shadow(radius: 3)
            Text(point.shortValue)
                .font(.system(size: 10, weight: .bold))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .foregroundColor(Color.black.opacity(0.8))
                .frame(width: size - 6)
        }
    }
}

struct DetailCard: View {
    let point: RadPoint
    let onClose: () -> Void

    private var timeText: String {
        guard let t = point.time else { return "время замера неизвестно" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateStyle = .medium
        f.timeStyle = .short
        return "замер: " + f.string(from: t)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(point.place)
                    .font(.headline)
                    .lineLimit(2)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundColor(Color.secondary)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(String(format: "%.3f", point.usvh))
                    .font(.system(size: 30, weight: .heavy))
                Text("мкЗв/ч")
                    .foregroundColor(Color.secondary)
            }
            Text(point.level.title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(point.level.color)
            Text(point.source + " · " + timeText)
                .font(.caption)
                .foregroundColor(Color.secondary)
            if !point.note.isEmpty {
                Text(point.note)
                    .font(.caption2)
                    .foregroundColor(Color.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct InfoSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Что показано")
                        .font(.headline)
                    Text("Мощность дозы гамма-излучения в микрозивертах в час (мкЗв/ч). Обычный природный фон: примерно 0,05–0,20 мкЗв/ч, местами до 0,3. В горах и при перелётах значения выше.")
                    Text("Цвета")
                        .font(.headline)
                    Text("Зелёный: до 0,3. Жёлтый: 0,3–0,6. Оранжевый: 0,6–1,2. Красный: выше 1,2 мкЗв/ч. Если в одной области много точек, показана точка с наибольшим значением.")
                    Text("Источники данных")
                        .font(.headline)
                    Text("BfS: около 1 600 постоянных станций Германии, последнее часовое значение. © Bundesamt für Strahlenschutz.")
                    Text("Safecast: замеры волонтёров с дозиметрами (открытые данные, CC0). Это не постоянные станции: замеры сделаны в разное время, иногда много лет назад, а пересчёт из CPM в мкЗв/ч приблизительный. В России и многих других странах точек мало.")
                    Text("Важно")
                        .font(.headline)
                    Text("Приложение показывает открытые данные как есть и не заменяет официальный мониторинг. Для решений о безопасности используйте данные профильных служб (в России это Росгидромет и МЧС).")
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("О данных")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }
}
