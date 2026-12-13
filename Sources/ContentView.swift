import SwiftUI

struct ContentView: View {
    @EnvironmentObject var monitor: HeartRateMonitor
    @AppStorage("low") private var low = 135
    @AppStorage("high") private var high = 150

    var body: some View {
        VStack(spacing: 24) {
            Text(monitor.status).foregroundStyle(.secondary)
            Text(monitor.bpm.map(String.init) ?? "--")
                .font(.system(size: 110, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
            Stepper("Lower limit: \(low) bpm", value: $low, in: 60...(high - 5))
            Stepper("Upper limit: \(high) bpm", value: $high, in: (low + 5)...220)
            Button(monitor.running ? "Stop run" : "Start run") {
                monitor.running ? monitor.stop() : monitor.start()
            }
            .font(.title2.bold())
            .buttonStyle(.borderedProminent)
            .tint(monitor.running ? .red : .green)
        }
        .padding()
    }

    private var color: Color {
        guard let bpm = monitor.bpm else { return .gray }
        if bpm > high { return .red }
        if bpm < low { return .blue }
        return .green
    }
}
