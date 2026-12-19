import UIKit
import MapKit
import CoreLocation

// Известные места радиоактивного загрязнения. Положение и радиусы ориентировочные.
struct ContamZone {
    let name: String
    let latitude: Double
    let longitude: Double
    let radiusKm: Double
    let text: String

    var coordinate: CLLocationCoordinate2D {
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    static let all: [ContamZone] = [
        ContamZone(
            name: "Чернобыль",
            latitude: 51.389, longitude: 30.099, radiusKm: 30,
            text: "Авария 1986 года. Вокруг станции зона отчуждения радиусом около 30 км. Загрязнение цезием-137 неравномерное: отдельные участки в Украине, Беларуси и на западе России (Брянская область) загрязнены и сегодня."
        ),
        ContamZone(
            name: "Фукусима-1",
            latitude: 37.421, longitude: 141.033, radiusKm: 20,
            text: "Авария 2011 года. Вокруг станции была зона эвакуации радиусом около 20 км, часть территорий остаётся с ограничениями. Загрязнение вытянуто на северо-запад."
        ),
        ContamZone(
            name: "Маяк (Озёрск), Южный Урал",
            latitude: 55.70, longitude: 60.85, radiusKm: 30,
            text: "Комбинат по производству плутония. Сбросы в реку Течу, озеро Карачай и авария 1957 года (Кыштымская) создали один из самых загрязнённых районов мира. Часть территории закрыта."
        ),
        ContamZone(
            name: "Семипалатинский полигон",
            latitude: 50.43, longitude: 77.73, radiusKm: 75,
            text: "Около 450 ядерных испытаний в 1949–1989 годах (Казахстан). Часть территории до сих пор загрязнена."
        ),
        ContamZone(
            name: "Бикини",
            latitude: 11.60, longitude: 165.38, radiusKm: 15,
            text: "Маршалловы острова: 23 ядерных испытания США в 1946–1958 годах. Атолл остаётся непригодным для постоянного проживания."
        ),
        ContamZone(
            name: "Хэнфорд, США",
            latitude: 46.55, longitude: -119.49, radiusKm: 22,
            text: "Бывший комплекс по производству плутония (штат Вашингтон). Крупнейшая в США программа очистки радиоактивных отходов."
        ),
        ContamZone(
            name: "Невадский полигон, США",
            latitude: 37.10, longitude: -116.05, radiusKm: 33,
            text: "Около 900 ядерных испытаний в 1951–1992 годах. Часть площадки остаётся загрязнённой и закрытой."
        ),
        ContamZone(
            name: "Маралинга, Австралия",
            latitude: -30.16, longitude: 131.58, radiusKm: 20,
            text: "Британские ядерные испытания 1950-х годов. После очистки часть территории вернули, но ограничения сохранялись."
        ),
        ContamZone(
            name: "Моруроа, Полинезия",
            latitude: -21.83, longitude: -138.88, radiusKm: 15,
            text: "Французские ядерные испытания 1966–1996 годов на атоллах Моруроа и Фангатауфа."
        )
    ]
}

final class ZoneAnnotation: MKPointAnnotation {
    var text = ""
}
