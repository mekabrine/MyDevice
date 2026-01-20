import SwiftUI

struct ContentView: View {
    @ObservedObject var monitor: DeviceMonitor
    private var showTimeToEmpty: Bool { monitor.batteryState == .unplugged }
    private var showTimeToFull: Bool { monitor.batteryState == .charging || monitor.batteryState == .full }

    var body: some View {
        NavigationStack {
            List {
                Section(header: Text("Device")) {
                    row("Battery", "\(Int((monitor.batteryLevel * 100).rounded()))%")
                    row("State", monitor.batteryStateDescription)
                    row("Low Power Mode", monitor.isLowPowerMode ? "On" : "Off")
                    row("Temperature", monitor.thermalStateDescription)

                    row("iOS", "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                    row("Model", UIDevice.current.model)
                }

                Section(header: Text("Estimates")) {
                    if showTimeToEmpty {
                        estimateRow("Time to empty", monitor.timeToEmptyText)
                    }
                    if showTimeToFull {
                        estimateRow("Time to full", monitor.batteryState == .full ? "Full" : monitor.timeToFullText)
                    }
                }
            }
            .navigationTitle("Device Monitor")
        }
        .onAppear {
            monitor.startBackgroundMonitoring()
        }
        .onDisappear {
            monitor.stopBackgroundMonitoring()
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private func estimateRow(_ title: String, _ value: String) -> some View {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let display = trimmed.isEmpty ? "Estimating…" : trimmed
        let isEstimating = (display == "Estimating…")

        return HStack {
            Text(title)
            Spacer()
            Text(display)
                .monospacedDigit()
                .foregroundStyle(isEstimating ? .secondary : .primary)
        }
    }
}
