import SwiftUI

@main
struct InstallSmokeTestApp: App {
    var body: some Scene {
        WindowGroup {
            CounterView()
        }
    }
}

private struct CounterView: View {
    @State private var count = 1

    var body: some View {
        VStack(spacing: 32) {
            Text("Install Smoke Test")
                .font(.headline)

            Text(count.formatted())
                .font(.system(size: 80, weight: .bold, design: .rounded))
                .accessibilityLabel("Count: \(count)")

            HStack(spacing: 24) {
                CounterButton(title: "Minus", systemImage: "minus") {
                    count -= 1
                }

                CounterButton(title: "Add", systemImage: "plus") {
                    count += 1
                }
            }
        }
        .padding(32)
    }
}

private struct CounterButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(minWidth: 88)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}
