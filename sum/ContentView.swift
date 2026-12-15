import SwiftUI

struct ContentView: View {
    @State private var a = ""
    @State private var b = ""

    private var result: Double {
        (Double(a.replacingOccurrences(of: ",", with: ".")) ?? 0) +
        (Double(b.replacingOccurrences(of: ",", with: ".")) ?? 0)
    }

    var body: some View {
        VStack(spacing: 20) {
            Text("Сумма").font(.largeTitle).bold()
            TextField("Первое число", text: $a)
                .keyboardType(.decimalPad)
                .textFieldStyle(.roundedBorder)
            TextField("Второе число", text: $b)
                .keyboardType(.decimalPad)
                .textFieldStyle(.roundedBorder)
            Text("= \(result.formatted())")
                .font(.system(size: 40, weight: .semibold))
        }
        .padding()
    }
}
