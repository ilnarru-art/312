import SwiftUI

struct ContentView: View {
    @StateObject private var vm = SongViewModel()
    @AppStorage("auddToken") private var token = "test"
    @State private var showSettings = false

    var body: some View {
        ZStack {
            NowBackground()
            VStack(spacing: 20) {
                header
                Spacer(minLength: 0)
                stage
                Spacer(minLength: 0)
                Text("Чтобы узнать песню на этом iPhone: нажмите «Узнать», сразу откройте музыкальное приложение и включите песню (запись идёт 12 секунд), затем вернитесь сюда.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundColor(Color.white.opacity(0.5))
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) {
            TokenSettings(token: $token)
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Что играет?")
                    .font(.system(size: 34, weight: .heavy))
                    .foregroundColor(Color.white)
                Text("Узнаю название песни по звуку")
                    .font(.subheadline)
                    .foregroundColor(Color.white.opacity(0.6))
            }
            Spacer()
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(Color.white)
                    .frame(width: 46, height: 46)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Circle())
            }
        }
    }

    @ViewBuilder
    private var stage: some View {
        switch vm.phase {
        case .idle:
            ListenButton { vm.start(token: token) }
        case .listening:
            ListeningView(recorder: vm.recorder) { vm.cancel() }
        case .searching:
            VStack(spacing: 18) {
                ProgressView()
                    .scaleEffect(1.6)
                    .tint(Color.white)
                Text("Ищу в базе…")
                    .font(.headline)
                    .foregroundColor(Color.white.opacity(0.8))
            }
        case .found(let song):
            VStack(spacing: 24) {
                SongCard(song: song)
                PillButton(title: "Слушать ещё раз") { vm.reset() }
            }
        case .notFound:
            MessageView(icon: "questionmark.circle", text: "Песню не удалось найти. Поднесите iPhone ближе к источнику звука или попробуйте другой момент песни.") { vm.reset() }
        case .failed(let message):
            MessageView(icon: "exclamationmark.triangle", text: message) { vm.reset() }
        }
    }
}

struct NowBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.07, green: 0.05, blue: 0.16), Color(red: 0.16, green: 0.05, blue: 0.22)],
                startPoint: .top,
                endPoint: .bottom
            )
            Circle()
                .fill(Color(red: 0.93, green: 0.22, blue: 0.53).opacity(0.22))
                .frame(width: 420, height: 420)
                .blur(radius: 90)
                .offset(x: 120, y: -220)
            Circle()
                .fill(Color(red: 0.42, green: 0.24, blue: 0.92).opacity(0.25))
                .frame(width: 420, height: 420)
                .blur(radius: 90)
                .offset(x: -140, y: 260)
        }
        .ignoresSafeArea()
    }
}

struct ListenButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(LinearGradient(
                        colors: [Color(red: 1.0, green: 0.58, blue: 0.22), Color(red: 0.93, green: 0.22, blue: 0.53), Color(red: 0.42, green: 0.24, blue: 0.92)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                    .frame(width: 190, height: 190)
                    .shadow(color: Color(red: 0.93, green: 0.22, blue: 0.53).opacity(0.55), radius: 34)
                VStack(spacing: 8) {
                    Image(systemName: "music.note")
                        .font(.system(size: 56, weight: .bold))
                    Text("Узнать")
                        .font(.title3.weight(.bold))
                }
                .foregroundColor(Color.white)
            }
        }
        .buttonStyle(.plain)
    }
}

struct ListeningView: View {
    @ObservedObject var recorder: SongRecorder
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 28) {
            ZStack {
                ForEach(0..<3) { i in
                    let size = 190.0 + Double(i) * 56.0 + recorder.level * 46.0
                    Circle()
                        .stroke(Color.white.opacity(0.30 - Double(i) * 0.08), lineWidth: 3)
                        .frame(width: size, height: size)
                }
                Circle()
                    .fill(LinearGradient(
                        colors: [Color(red: 1.0, green: 0.58, blue: 0.22), Color(red: 0.93, green: 0.22, blue: 0.53), Color(red: 0.42, green: 0.24, blue: 0.92)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                    .frame(width: 170, height: 170)
                Image(systemName: "waveform")
                    .font(.system(size: 58, weight: .bold))
                    .foregroundColor(Color.white)
            }
            .frame(height: 340)
            .animation(.easeOut(duration: 0.12), value: recorder.level)

            let left = max(0, Int((recorder.duration - recorder.elapsed).rounded(.up)))
            Text("Слушаю… осталось \(left) с")
                .font(.headline)
                .foregroundColor(Color.white.opacity(0.85))

            PillButton(title: "Отмена", action: onCancel)
        }
    }
}

struct PillButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundColor(Color.white)
                .padding(.horizontal, 26)
                .padding(.vertical, 12)
                .background(Color.white.opacity(0.16))
                .clipShape(Capsule())
        }
    }
}

struct SongCard: View {
    let song: SongResult
    @State private var copied = false

    private var subtitle: String {
        var parts: [String] = []
        if !song.album.isEmpty { parts.append(song.album) }
        if !song.year.isEmpty { parts.append(song.year) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "music.note")
                .font(.system(size: 38, weight: .bold))
                .foregroundColor(Color.white)
                .frame(width: 84, height: 84)
                .background(LinearGradient(
                    colors: [Color(red: 1.0, green: 0.58, blue: 0.22), Color(red: 0.93, green: 0.22, blue: 0.53)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .clipShape(Circle())
            Text(song.title)
                .font(.system(size: 30, weight: .heavy))
                .multilineTextAlignment(.center)
                .foregroundColor(Color.white)
            Text(song.artist)
                .font(.title3)
                .multilineTextAlignment(.center)
                .foregroundColor(Color.white.opacity(0.8))
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundColor(Color.white.opacity(0.5))
            }
            HStack(spacing: 12) {
                Button {
                    UIPasteboard.general.string = "\(song.artist) — \(song.title)"
                    copied = true
                } label: {
                    Label(copied ? "Скопировано" : "Копировать", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(Color.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                }
                if let link = song.link {
                    Link(destination: link) {
                        Label("Открыть", systemImage: "arrow.up.right.square")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(Color.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                    }
                }
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 28)
                .fill(Color.white.opacity(0.08))
        )
    }
}

struct MessageView: View {
    let icon: String
    let text: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: icon)
                .font(.system(size: 52, weight: .semibold))
                .foregroundColor(Color.white.opacity(0.85))
            Text(text)
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundColor(Color.white.opacity(0.85))
            PillButton(title: "Попробовать ещё раз", action: retry)
        }
    }
}

struct TokenSettings: View {
    @Binding var token: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Ключ AudD")) {
                    TextField("Ключ", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                }
                Section(footer: Text("Ключ test работает сразу, но даёт только 10 попыток в день. Для большего зарегистрируйтесь на dashboard.audd.io: первые 300 запросов бесплатны в течение 14 дней, дальше сервис платный.")) {
                    Link("Открыть dashboard.audd.io", destination: URL(string: "https://dashboard.audd.io")!)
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
