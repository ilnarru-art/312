import UIKit
import SwiftUI
import MapKit
import CoreLocation

struct RadMapView: UIViewRepresentable {
    @Binding var region: MKCoordinateRegion
    let points: [RadPoint]
    let heat: [HeatSample]
    let showHeat: Bool
    let showZones: Bool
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
        map.addOverlay(context.coordinator.heatOverlay, level: .aboveLabels)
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

        let coord = context.coordinator
        if showZones != coord.zonesShown {
            coord.zonesShown = showZones
            if showZones {
                for z in ContamZone.all {
                    let circle = MKCircle(center: z.coordinate, radius: z.radiusKm * 1000.0)
                    coord.zoneCircles.append(circle)
                    map.addOverlay(circle, level: .aboveLabels)
                    let note = ZoneAnnotation()
                    note.coordinate = z.coordinate
                    note.title = z.name
                    note.text = z.text
                    coord.zoneNotes.append(note)
                    map.addAnnotation(note)
                }
            } else {
                map.removeOverlays(coord.zoneCircles)
                map.removeAnnotations(coord.zoneNotes)
                coord.zoneCircles = []
                coord.zoneNotes = []
            }
        }

        let heatLayer = context.coordinator.heatOverlay
        if heatLayer.update(samples: heat, enabled: showHeat) {
            if let r = map.renderer(for: heatLayer) {
                r.setNeedsDisplay()
            }
        }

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
        let heatOverlay = HeatOverlay()
        var zonesShown = false
        var zoneCircles: [MKCircle] = []
        var zoneNotes: [ZoneAnnotation] = []

        init(_ parent: RadMapView) {
            self.parent = parent
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let h = overlay as? HeatOverlay {
                return HeatRenderer(heat: h)
            }
            if let circle = overlay as? MKCircle {
                let r = MKCircleRenderer(circle: circle)
                r.fillColor = UIColor.systemRed.withAlphaComponent(0.18)
                r.strokeColor = UIColor.systemRed.withAlphaComponent(0.85)
                r.lineWidth = 1.5
                return r
            }
            if let tile = overlay as? MKTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tile)
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let zone = annotation as? ZoneAnnotation {
                let zid = "zone"
                let zv = (mapView.dequeueReusableAnnotationView(withIdentifier: zid) as? MKMarkerAnnotationView)
                    ?? MKMarkerAnnotationView(annotation: zone, reuseIdentifier: zid)
                zv.annotation = zone
                zv.markerTintColor = UIColor.systemRed
                zv.glyphImage = UIImage(systemName: "exclamationmark.triangle.fill")
                zv.canShowCallout = true
                let label = UILabel()
                label.numberOfLines = 0
                label.font = UIFont.systemFont(ofSize: 12)
                label.text = zone.text + "\n(положение и радиус ориентировочные)"
                label.widthAnchor.constraint(equalToConstant: 250).isActive = true
                zv.detailCalloutAccessoryView = label
                return zv
            }
            guard let ann = annotation as? RadAnnotation else { return nil }
            let identifier = "rad"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
                ?? MKAnnotationView(annotation: ann, reuseIdentifier: identifier)
            view.annotation = ann
            view.canShowCallout = false
            view.image = RadMapView.markerImage(point: ann.point, selected: ann.point.id == parent.selectedID)
            return view
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            if let ann = view.annotation as? RadAnnotation {
                parent.onSelect(ann.point)
            }
            mapView.deselectAnnotation(view.annotation, animated: false)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            let newRegion = mapView.region
            DispatchQueue.main.async {
                self.parent.region = newRegion
            }
        }
    }
}

// MARK: - Экран

