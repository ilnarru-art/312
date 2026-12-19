import SwiftUI
import MapKit
import CoreLocation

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
                    Text("Тепловая карта")
                        .font(.headline)
                    Text("Цветная заливка рассчитана по замерам ближайших станций (интерполяция): синий и зелёный — обычный фон, жёлтый и оранжевый — выше обычного, красный и фиолетовый — высокий уровень. Заливка есть только рядом со станциями: до 45 км от станции BfS и до 10 км от замера Safecast. Дальше карта не закрашена, потому что данных нет. Кнопка с квадратиками переключает заливку и точки. Это текущая мощность дозы, а не карта загрязнения почвы цезием-137 после аварий.")
                    Text("Зоны загрязнения")
                        .font(.headline)
                    Text("Кнопка с треугольником на верхней карточке показывает красными кругами известные места радиоактивного загрязнения: Чернобыль, Фукусима, Маяк, Семипалатинск и другие. Положение и радиусы ориентировочные, это не измерения. Нажмите на значок, чтобы прочитать описание.")
                    Text("Старые замеры")
                        .font(.headline)
                    Text("При приближении карты (масштаб меньше примерно 4°) приложение само подгружает замеры Safecast вокруг центра экрана. Это архив волонтёров с 2011 года, дата замера у каждой точки показана в карточке.")
                    Text("Цвета точек")
                        .font(.headline)
                    Text("Зелёный: до 0,3. Жёлтый: 0,3–0,6. Оранжевый: 0,6–1,2. Красный: выше 1,2 мкЗв/ч. Если в одной области много точек, показана точка с наибольшим значением.")
                    Text("Источники данных")
                        .font(.headline)
                    Text("BfS: около 1 600 постоянных станций Германии, последнее часовое значение. © Bundesamt für Strahlenschutz.")
                    Text("uRADMonitor: частные датчики по всему миру, значения приблизительные (пересчёт из CPM). Нужен бесплатный ключ: значок ключа на верхней карточке.")
                    Text("Safecast: замеры волонтёров с дозиметрами (открытые данные, CC0). Это не постоянные станции: замеры сделаны в разное время, иногда много лет назад, а пересчёт из CPM в мкЗв/ч приблизительный. В России и многих других странах точек мало.")
                    Text("Карта")
                        .font(.headline)
                    Text("Подложка: © участники OpenStreetMap (openstreetmap.org/copyright).")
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

struct KeySheet: View {
    @Binding var userID: String
    @Binding var userKey: String
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Как получить ключ") {
                    Text("1. Зарегистрируйтесь на сайте uradmonitor.com (бесплатно).\n2. Откройте личный кабинет (Dashboard): там показаны User ID и User Key.\n3. Впишите их ниже. Данные хранятся только на этом телефоне.")
                        .font(.footnote)
                }
                Section("Данные") {
                    TextField("User ID", text: $userID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                    SecureField("User Key", text: $userKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                }
                Section {
                    Button("Сохранить и загрузить датчики") {
                        onSave()
                        dismiss()
                    }
                }
            }
            .navigationTitle("uRADMonitor")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
    }
}
