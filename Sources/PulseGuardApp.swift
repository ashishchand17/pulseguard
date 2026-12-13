import SwiftUI

@main
struct PulseGuardApp: App {
    @StateObject private var monitor = HeartRateMonitor()
    var body: some Scene {
        WindowGroup { ContentView().environmentObject(monitor) }
    }
}
