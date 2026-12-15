import Foundation

struct NamedColor {
    let name: String
    let r: Double
    let g: Double
    let b: Double
}

enum ColorNamer {
    private static let palette: [NamedColor] = [
        NamedColor(name: "Белый", r: 255, g: 255, b: 255),
        NamedColor(name: "Чёрный", r: 0, g: 0, b: 0),
        NamedColor(name: "Серый", r: 128, g: 128, b: 128),
        NamedColor(name: "Светло-серый", r: 200, g: 200, b: 200),
        NamedColor(name: "Тёмно-серый", r: 64, g: 64, b: 64),
        NamedColor(name: "Красный", r: 220, g: 30, b: 30),
        NamedColor(name: "Тёмно-красный", r: 139, g: 0, b: 0),
        NamedColor(name: "Бордовый", r: 128, g: 0, b: 32),
        NamedColor(name: "Малиновый", r: 220, g: 20, b: 90),
        NamedColor(name: "Розовый", r: 255, g: 150, b: 190),
        NamedColor(name: "Ярко-розовый", r: 255, g: 20, b: 147),
        NamedColor(name: "Оранжевый", r: 255, g: 140, b: 0),
        NamedColor(name: "Персиковый", r: 255, g: 203, b: 164),
        NamedColor(name: "Лососевый", r: 250, g: 128, b: 114),
        NamedColor(name: "Коралловый", r: 255, g: 111, b: 97),
        NamedColor(name: "Терракотовый", r: 200, g: 90, b: 60),
        NamedColor(name: "Жёлтый", r: 255, g: 225, b: 0),
        NamedColor(name: "Светло-жёлтый", r: 255, g: 245, b: 150),
        NamedColor(name: "Золотой", r: 212, g: 175, b: 55),
        NamedColor(name: "Горчичный", r: 200, g: 160, b: 0),
        NamedColor(name: "Бежевый", r: 232, g: 215, b: 185),
        NamedColor(name: "Хаки", r: 190, g: 180, b: 120),
        NamedColor(name: "Светло-коричневый", r: 170, g: 120, b: 80),
        NamedColor(name: "Коричневый", r: 120, g: 72, b: 35),
        NamedColor(name: "Тёмно-коричневый", r: 70, g: 40, b: 20),
        NamedColor(name: "Салатовый", r: 160, g: 230, b: 60),
        NamedColor(name: "Светло-зелёный", r: 144, g: 238, b: 144),
        NamedColor(name: "Зелёный", r: 30, g: 160, b: 50),
        NamedColor(name: "Тёмно-зелёный", r: 10, g: 90, b: 40),
        NamedColor(name: "Оливковый", r: 110, g: 120, b: 30),
        NamedColor(name: "Изумрудный", r: 20, g: 170, b: 120),
        NamedColor(name: "Мятный", r: 170, g: 240, b: 210),
        NamedColor(name: "Бирюзовый", r: 30, g: 200, b: 200),
        NamedColor(name: "Голубой", r: 120, g: 200, b: 255),
        NamedColor(name: "Васильковый", r: 100, g: 149, b: 237),
        NamedColor(name: "Синий", r: 30, g: 70, b: 220),
        NamedColor(name: "Тёмно-синий", r: 15, g: 30, b: 100),
        NamedColor(name: "Фиолетовый", r: 130, g: 50, b: 200),
        NamedColor(name: "Сиреневый", r: 200, g: 160, b: 230),
        NamedColor(name: "Лавандовый", r: 230, g: 220, b: 250),
        NamedColor(name: "Пурпурный", r: 160, g: 30, b: 140),
        NamedColor(name: "Маджента", r: 255, g: 0, b: 255)
    ]

    private static let labPalette: [(String, [Double])] = ColorNamer.palette.map {
        ($0.name, ColorNamer.lab($0.r, $0.g, $0.b))
    }

    static func name(r: Double, g: Double, b: Double) -> String {
        let target = lab(r, g, b)
        var best = "—"
        var bestDistance = Double.greatestFiniteMagnitude
        for (name, value) in labPalette {
            let dl = target[0] - value[0]
            let da = target[1] - value[1]
            let db = target[2] - value[2]
            let distance = dl * dl + da * da + db * db
            if distance < bestDistance {
                bestDistance = distance
                best = name
            }
        }
        return best
    }

    static func lab(_ r: Double, _ g: Double, _ b: Double) -> [Double] {
        func linear(_ c: Double) -> Double {
            let v = c / 255.0
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        func f(_ t: Double) -> Double {
            return t > 0.008856 ? cbrt(t) : 7.787 * t + 16.0 / 116.0
        }
        let lr = linear(r)
        let lg = linear(g)
        let lb = linear(b)
        let x = (0.4124 * lr + 0.3576 * lg + 0.1805 * lb) / 0.95047
        let y = 0.2126 * lr + 0.7152 * lg + 0.0722 * lb
        let z = (0.0193 * lr + 0.1192 * lg + 0.9505 * lb) / 1.08883
        let fx = f(x)
        let fy = f(y)
        let fz = f(z)
        return [116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz)]
    }
}
