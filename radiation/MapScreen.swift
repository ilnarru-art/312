import SwiftUI
import MapKit
import CoreLocation

struct MapScreen: View {
    @StateObject private var vm = RadViewModel()
    @StateObject private var loc = LocationHelper()
    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 51.2, longitude: 10.4),
        span: MKCoordinateSpan(latitudeDelta: 9, longitudeDelta: 9)
    )
    @State private var selected: RadPoint?
    @State private var showInfo = false
    @State private var heatOn = true

    private var searchRadius: Double {
        let meters = region.span.latitudeDelta * 111_000.0 / 2.0
        return min(max(meters, 1000.0), 50_000.0)
    }

    private var showDots: Bool {
        return !heatOn || region.span.latitudeDelta < 2.5
    }

    var body: some View {
        ZStack {
            RadMapView(
                region: $region,
                points: showDots ? vm.visible(in: region) : [],
                heat: vm.heat,
                showHeat: heatOn,
                selectedID: selected?.id
            ) { p in
                selected = p
            }
            .ignoresSafeArea()

            VStack(spacing: 10) {
                topCard
                Spacer()
                if let s = selected {
                    DetailCard(point: s) { selected = nil }
                }
                bottomBar
                Text("Карта: © участники OpenStreetMap")
                    .font(.caption2)
                    .foregroundColor(Color.secondary)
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

    private var heatLegend: some View {
        VStack(spacing: 2) {
            LinearGradient(colors: HeatPalette.legendColors, startPoint: .leading, endPoint: .trailing)
                .frame(height: 10)
                .clipShape(Capsule())
            GeometryReader { g in
                ForEach(0..<HeatPalette.marks.count, id: \.self) { i in
                    Text(HeatPalette.marks[i].1)
                        .font(.caption2.weight(.semibold))
                        .position(
                            x: min(max(g.size.width * HeatPalette.marks[i].0, 14.0), g.size.width - 14.0),
                            y: 8
                        )
                }
            }
            .frame(height: 16)
            Text("мкЗв/ч · между станциями цвет рассчитан по ближайшим замерам")
                .font(.caption2)
                .foregroundColor(Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            if heatOn {
                heatLegend
            } else {
                HStack(spacing: 10) {
                    LegendItem(color: RadLevel.normal.color, text: "<0.3")
                    LegendItem(color: RadLevel.raised.color, text: "0.3–0.6")
                    LegendItem(color: RadLevel.high.color, text: "0.6–1.2")
                    LegendItem(color: RadLevel.danger.color, text: ">1.2")
                    Text("мкЗв/ч")
                        .font(.caption2)
                        .foregroundColor(Color.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
            }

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
                    heatOn.toggle()
                } label: {
                    Image(systemName: heatOn ? "square.grid.3x3.fill" : "mappin.and.ellipse")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 46, height: 46)
                        .background(.ultraThinMaterial, in: Circle())
                }
                Button {
                    Task { await vm.loadSafecast(center: region.center, radius: searchRadius) }
                } label: {
                    Label("Safecast здесь", systemImage: "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 14)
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
                    Text("Цвета точек")
                        .font(.headline)
                    Text("Зелёный: до 0,3. Жёлтый: 0,3–0,6. Оранжевый: 0,6–1,2. Красный: выше 1,2 мкЗв/ч. Если в одной области много точек, показана точка с наибольшим значением.")
                    Text("Источники данных")
                        .font(.headline)
                    Text("BfS: около 1 600 постоянных станций Германии, последнее часовое значение. © Bundesamt für Strahlenschutz.")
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
