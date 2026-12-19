import SwiftUI
import UIKit
import MapKit
import CoreLocation

// MARK: - Состояние

@MainActor
final class RadViewModel: ObservableObject {
    @Published var bfs: [RadPoint] = []
    @Published var safecast: [RadPoint] = []
    @Published var urad: [RadPoint] = []
    @Published var status = "Загружаю станции BfS…"
    @Published var loading = false
    @Published var heat: [HeatSample] = []

    private func rebuildHeat() {
        var list: [HeatSample] = []
        for p in bfs {
            list.append(HeatSample(coordinate: p.coordinate, value: p.usvh, radiusMeters: 45_000))
        }
        for p in safecast {
            list.append(HeatSample(coordinate: p.coordinate, value: p.usvh, radiusMeters: 10_000))
        }
        for p in urad {
            list.append(HeatSample(coordinate: p.coordinate, value: p.usvh, radiusMeters: 50_000))
        }
        heat = list
    }

    func loadBfS() async {
        loading = true
        status = "Загружаю станции BfS…"
        do {
            let list = try await BfSClient.fetch()
            bfs = list
            rebuildHeat()
            status = "Станции Германии (BfS): \(list.count). В других странах нажмите «Замеры Safecast»."
        } catch {
            status = error.localizedDescription
        }
        loading = false
    }

    func loadURad(id: String, key: String) async {
        let uid = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if uid.isEmpty || k.isEmpty {
            status = "Станции Германии (BfS): \(bfs.count). Для всего мира добавьте ключ uRADMonitor (значок ключа)."
            return
        }
        loading = true
        status = "Загружаю датчики uRADMonitor…"
        do {
            let list = try await URadClient.fetch(userID: uid, key: k)
            urad = list
            rebuildHeat()
            status = "Датчики uRADMonitor: \(list.count) (\(URadClient.lastReport)). Станции BfS: \(bfs.count)."
        } catch {
            status = error.localizedDescription
        }
        loading = false
    }

    private var autoCenter: CLLocationCoordinate2D?
    private var autoRadius = 0.0

    // Автоматическая подгрузка замеров Safecast для видимой области
    func autoLoadSafecast(center: CLLocationCoordinate2D, radius: Double) async {
        if loading { return }
        if let c = autoCenter {
            let a = CLLocation(latitude: c.latitude, longitude: c.longitude)
            let b = CLLocation(latitude: center.latitude, longitude: center.longitude)
            if a.distance(from: b) < autoRadius * 0.4 && radius <= autoRadius * 1.5 { return }
        }
        autoCenter = center
        autoRadius = radius
        await loadSafecast(center: center, radius: radius)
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
            rebuildHeat()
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
        for p in bfs + safecast + urad {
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

