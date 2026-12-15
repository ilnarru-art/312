import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var model = AnalyzerViewModel()
    @AppStorage("modulateKey") private var apiKey = ""
    @State private var showSettings = false
    @State private var showImporter = false

    private var isBusy: Bool {
        switch model.phase {
        case .recording, .analyzing: return true
        default: return false
        }
    }

    private var keyIsEmpty: Bool {
        apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
                VStack(spacing: 22) {
                    header

                    Picker("Где играет песня", selection: $model.source) {
                        ForEach(RecordSource.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(isBusy)

                    Text(model.source.tip)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    stage

                    if !isBusy {
                        Button {
                            if keyIsEmpty { showSettings = true } else { showImporter = true }
                        } label: {
                            Label("Выбрать файл с iPhone", systemImage: "folder")
                        }
                        .buttonStyle(.bordered)
                    }

                    Text("Результат — оценка нейросетевой модели, а не доказательство. Анализируется только звук: кто написал текст, определить нельзя. Запись отправляется на сервер Modulate.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) {
            SettingsView(apiKey: $apiKey)
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio]) { result in
            if case .success(let url) = result {
                model.analyzeImported(url: url, key: apiKey)
            }
        }
        .onAppear {
            if keyIsEmpty { showSettings = true }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Кто поёт").font(.largeTitle.bold())
                Text("Человек или нейросеть?")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title3)
                    .padding(10)
                    .background(Color.white.opacity(0.1), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var stage: some View {
        switch model.phase {
        case .idle:
            startButton
        case .recording:
            RecordingView(recorder: model.recorder) { model.stopRecording() }
        case .analyzing:
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text("Анализирую запись…").foregroundStyle(.secondary)
            }
            .padding(.vertical, 40)
        case .result(let analysis):
            VStack(spacing: 16) {
                ResultCard(analysis: analysis)
                againButton
            }
        case .failed(let message):
            VStack(spacing: 16) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .multilineTextAlignment(.center)
                againButton
            }
        }
    }

    private var againButton: some View {
        Button("Проверить ещё раз") { model.reset() }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
    }

    private var startButton: some View {
        VStack(spacing: 14) {
            Button {
                if keyIsEmpty { showSettings = true } else { model.start(key: apiKey) }
            } label: {
                ZStack {
                    Circle()
                        .fill(LinearGradient(
                            colors: [
                                Color(red: 1.0, green: 0.45, blue: 0.35),
                                Color(red: 0.7, green: 0.35, blue: 1.0),
                                Color(red: 0.2, green: 0.85, blue: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing))
                        .frame(width: 132, height: 132)
                        .shadow(color: Color.purple.opacity(0.6), radius: 24)
                    Image(systemName: "waveform")
                        .font(.system(size: 52, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)
            Text("Слушать 30 секунд").font(.headline)
        }
        .padding(.vertical, 20)
    }
}

struct AppBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.04, green: 0.03, blue: 0.11),
                Color(red: 0.10, green: 0.06, blue: 0.26)
            ],
            startPoint: .top,
            endPoint: .bottom)
        .ignoresSafeArea()
    }
}

struct RecordingView: View {
    @ObservedObject var recorder: AudioRecorder
    let onStop: () -> Void

    private var timeText: String {
        let remaining = max(0, Int((recorder.maxSeconds - recorder.elapsed).rounded(.up)))
        return String(format: "0:%02d", remaining)
    }

    var body: some View {
        VStack(spacing: 18) {
            Text(timeText)
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .monospacedDigit()
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<recorder.levels.count, id: \.self) { i in
                    Capsule()
                        .fill(barColor(i))
                        .frame(width: 5, height: 6 + recorder.levels[i] * 70)
                }
            }
            .frame(height: 80)
            ProgressView(value: min(recorder.elapsed / recorder.maxSeconds, 1))
                .tint(.purple)
            Button(action: onStop) {
                Label("Остановить и проверить", systemImage: "stop.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
        }
        .padding(.vertical, 10)
    }

    private func barColor(_ index: Int) -> Color {
        let t = Double(index) / Double(max(recorder.levels.count - 1, 1))
        return Color(hue: 0.05 + 0.55 * t, saturation: 0.75, brightness: 1.0)
    }
}

struct ResultCard: View {
    let analysis: Analysis

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: analysis.icon)
                .font(.system(size: 44))
                .foregroundStyle(analysis.color)
            Text(analysis.title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(analysis.subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            ScoreBar(score: analysis.aiScore)
            VStack(spacing: 8) {
                row("Вероятность ИИ в вокале", analysis.vocalAI)
                row("Вероятность ИИ в музыке", analysis.instrumentalAI)
                row("Доля вокала в записи", analysis.vocalShare)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    @ViewBuilder
    private func row(_ title: String, _ value: Double?) -> some View {
        if let value = value {
            HStack {
                Text(title).foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(value.rounded())) %").bold()
            }
            .font(.subheadline)
        }
    }
}

struct ScoreBar: View {
    let score: Double

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let x = geo.size.width * CGFloat(min(max(score, 0), 100) / 100)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(
                            colors: [.green, .yellow, .red],
                            startPoint: .leading,
                            endPoint: .trailing))
                        .frame(height: 10)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 22, height: 22)
                        .shadow(radius: 3)
                        .offset(x: min(max(x - 11, 0), geo.size.width - 22))
                }
                .frame(height: 22)
            }
            .frame(height: 22)
            HStack {
                Text("Человек")
                Spacer()
                Text("Нейросеть")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

struct SettingsView: View {
    @Binding var apiKey: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section(
                    header: Text("Ключ API Modulate"),
                    footer: Text("Ключ хранится только на этом iPhone и нужен, чтобы приложение могло отправлять запись на проверку.")
                ) {
                    SecureField("Вставьте ключ", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section {
                    Link("Получить ключ на platform.modulate.ai",
                         destination: URL(string: "https://platform.modulate.ai/signup-request")!)
                }
            }
            .navigationTitle("Настройки")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }
}
