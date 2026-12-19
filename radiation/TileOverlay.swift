import SwiftUI
import UIKit
import MapKit
import CoreLocation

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
        fetchTile(url: url, attempt: 1, result: result)
    }

    private func fetchTile(url: URL, attempt: Int, result: @escaping (Data?, Error?) -> Void) {
        var request = URLRequest(url: url)
        request.setValue("RadiationMap/1.0 (personal iOS app)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let data = data, code == 200, error == nil {
                result(data, nil)
                return
            }
            if attempt < 4, let self = self {
                let delay = 0.6 * Double(attempt)
                DispatchQueue.global().asyncAfter(deadline: .now() + delay) {
                    self.fetchTile(url: url, attempt: attempt + 1, result: result)
                }
            } else {
                result(nil, error)
            }
        }.resume()
    }
}

