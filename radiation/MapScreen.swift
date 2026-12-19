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
    @State private var showKey = false
    @State private var zonesOn = false
    @AppStorage("uradID") private var uradID = ""
    @AppStorage("uradKey") private var uradKey = ""

    private var searchRadius: Double {
        let meters = region.span.latitudeDelta * 111_000.0 / 2.0
        return min(max(meters, 1000.0), 50_000.0)
    }

    private var regionKey: String {
        let lat = Int((region.center.latitude * 10.0).rounded())
        let lon = Int((region.center.longitude * 10.0).rounded())
        let span = Int((region.span.latitudeDelta * 10.0).rounded())
        return "\(lat)_\(lon)_\(span)"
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
                showZones: zonesOn,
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
        .task {
            await vm.loadBfS()
            await vm.loadURad(id: uradID, key: uradKey)
        }
        .task(id: regionKey) {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if Task.isCancelled { return }
            if region.span.latitudeDelta < 4.0 {
                await vm.autoLoadSafecast(center: region.center, radius: searchRadius)
            }
        }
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
        .sheet(isPresented: $showKey) {
            KeySheet(userID: $uradID, userKey: $uradKey) {
                Task { await vm.loadURad(id: uradID, key: uradKey) }
            }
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
            Button {
                zonesOn.toggle()
            } label: {
                Image(systemName: zonesOn ? "exclamationmark.triangle.fill" : "exclamationmark.triangle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(zonesOn ? Color.red : Color.accentColor)
                    .frame(width: 36, height: 36)
            }
            Button {
                showKey = true
            } label: {
                Image(systemName: "key.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 36, height: 36)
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

