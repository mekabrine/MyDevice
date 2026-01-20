import SwiftUI

struct ContentView: View {
    @ObservedObject var monitor: DeviceMonitor
    @StateObject private var magnetic = MagneticFieldMonitor.shared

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
                    if showTimeToEmpty {
                        row("Time to empty", monitor.timeToEmptyText)
                    }
                    if showTimeToFull {
                        row("Time to full", monitor.batteryState == .full ? "Full" : monitor.timeToFullText)
                    }

                    row("iOS", "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                    row("Model", UIDevice.current.model)
                    row("Jailbroken?", monitor.isJailbroken ? "Yes" : "No")
                }

                Section(header: Text("Battery Trend (last checks)")) {
                    if monitor.checks.isEmpty {
                        Text("No checks yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        BatteryHistoryGraph(checks: monitor.checks)
                            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                            .listRowSeparator(Visibility.hidden)
                    }
                }

                Section(header: Text("Sensors")) {
                    if magnetic.isAvailable {
                        row("Magnetic (µT)", magnetic.magnitudeText)
                        row("Δ from baseline", magnetic.deltaText)
                        NavigationLink("Open Magnetic Field Details") {
                            MagneticFieldView()
                        }
                    } else {
                        Text("Magnetometer not available (or running on Simulator).")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Device Monitor")
        }
        .onAppear {
            monitor.startBackgroundMonitoring()
            magnetic.start()
        }
        .onDisappear {
            monitor.stopBackgroundMonitoring()
            // leave magnetic running only if you want it globally; otherwise stop:
            // magnetic.stop()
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
}
