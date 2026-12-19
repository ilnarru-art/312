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

