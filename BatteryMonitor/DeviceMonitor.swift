import Foundation
import SwiftUI
import UIKit
import BackgroundTasks
import Darwin

struct BatteryCheck: Identifiable, Codable, Equatable {
    let id: UUID
    let date: Date
    let level: Double
    let isCharging: Bool
    let isLowPower: Bool

    init(date: Date, level: Double, isCharging: Bool, isLowPower: Bool) {
        self.id = UUID()
        self.date = date
        self.level = level
        self.isCharging = isCharging
        self.isLowPower = isLowPower
    }

    static func formatShortDuration(_ seconds: TimeInterval) -> String {
        if !seconds.isFinite || seconds < 0 { return "—" }
        let s = Int(seconds.rounded())
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m" }
        return "\(sec)s"
    }
}

final class DeviceMonitor: ObservableObject {
    static let shared = DeviceMonitor()

    private static let refreshTaskId = "com.mekabrine.BatteryMonitor.refresh"
    private static let processingTaskId = "com.mekabrine.BatteryMonitor.processing"

    @Published private(set) var batteryLevel: Double = 0
    @Published private(set) var batteryState: UIDevice.BatteryState = .unknown
    @Published private(set) var batteryStateDescription: String = "Unknown"
    @Published private(set) var isLowPowerMode: Bool = false
    @Published private(set) var thermalStateDescription: String = "Normal"

    @Published private(set) var timeToEmptyText: String = "Estimating…"
    @Published private(set) var timeToFullText: String = "Estimating…"
    @Published private(set) var isJailbroken: Bool = false

    @Published private(set) var checks: [BatteryCheck] = []
    @Published private(set) var isMonitoring: Bool = false

    private var timer: Timer?
    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    private let checksStoreKey = "BatteryMonitor.checks.v1"
    private let maxChecksToKeep = 2000
    private static let iokitHandle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)

    private init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        loadChecks()

        NotificationCenter.default.addObserver(self, selector: #selector(powerStateChanged),
                                               name: .NSProcessInfoPowerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(thermalStateChanged),
                                               name: ProcessInfo.thermalStateDidChangeNotification, object: nil)

        refreshNow()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        stopBackgroundMonitoring()
        UIDevice.current.isBatteryMonitoringEnabled = false
    }

    func startBackgroundMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true

        beginBackgroundTaskIfPossible()

        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.refreshNow()
        }
        RunLoop.main.add(timer!, forMode: .common)

        refreshNow()
        scheduleBackgroundTasks()
    }

    func stopBackgroundMonitoring() {
        isMonitoring = false
        timer?.invalidate()
        timer = nil
        endBackgroundTaskIfNeeded()
    }

    func refreshNow() {
        let device = UIDevice.current
        let now = Date()

        let rawLevel = Double(device.batteryLevel)
        let level = rawLevel.isFinite && rawLevel >= 0 ? rawLevel : batteryLevel
        let state = device.batteryState

        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let thermal = Self.describeThermal(ProcessInfo.processInfo.thermalState)

        DispatchQueue.main.async {
            self.batteryLevel = min(1, max(0, level))
            self.batteryState = state
            self.batteryStateDescription = Self.describeBatteryState(state)
            self.isLowPowerMode = lowPower
            self.thermalStateDescription = thermal

            self.appendCheck(now: now, level: self.batteryLevel, state: state, lowPower: lowPower)
            self.updateTimeEstimates(state: state)
            self.isJailbroken = Self.detectJailbreak()
        }
    }

    private func appendCheck(now: Date, level: Double, state: UIDevice.BatteryState, lowPower: Bool) {
        let isCharging = (state == .charging || state == .full)
        checks.append(BatteryCheck(date: now, level: level, isCharging: isCharging, isLowPower: lowPower))

        if checks.count > maxChecksToKeep {
            checks.removeFirst(checks.count - maxChecksToKeep)
        }
        saveChecks()
    }

    private func saveChecks() {
        do {
            let data = try JSONEncoder().encode(checks)
            UserDefaults.standard.set(data, forKey: checksStoreKey)
        } catch { }
    }

    private func loadChecks() {
        guard let data = UserDefaults.standard.data(forKey: checksStoreKey) else { return }
        do {
            checks = try JSONDecoder().decode([BatteryCheck].self, from: data)
        } catch {
            checks = []
        }
    }

    @objc private func powerStateChanged() {
        isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    @objc private func thermalStateChanged() {
        thermalStateDescription = Self.describeThermal(ProcessInfo.processInfo.thermalState)
    }

    // MARK: - Time estimates (private API)
    private func updateTimeEstimates(state: UIDevice.BatteryState) {
        let estimate = Self.powerSourceEstimate()
        let emptyMinutes = estimate?.timeToEmptyMinutes
        let fullMinutes = estimate?.timeToFullMinutes

        if let minutes = emptyMinutes {
            timeToEmptyText = Self.formatDuration(TimeInterval(minutes * 60))
        } else {
            timeToEmptyText = "Estimating…"
        }

        if state == .full {
            timeToFullText = "Full"
        } else if let minutes = fullMinutes {
            timeToFullText = Self.formatDuration(TimeInterval(minutes * 60))
        } else {
            timeToFullText = "Estimating…"
        }
    }

    private struct PowerSourceEstimate {
        let timeToEmptyMinutes: Int?
        let timeToFullMinutes: Int?
    }

    private static func powerSourceEstimate() -> PowerSourceEstimate? {
        guard let handle = iokitHandle else { return nil }

        typealias IOPSCopyPowerSourcesInfoType = @convention(c) () -> Unmanaged<CFTypeRef>?
        typealias IOPSCopyPowerSourcesListType = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
        typealias IOPSCopyPowerSourcesDescriptionType = @convention(c) (CFTypeRef, CFTypeRef) -> Unmanaged<CFDictionary>?

        func load<T>(_ name: String, _ type: T.Type) -> T? {
            guard let sym = dlsym(handle, name) else { return nil }
            return unsafeBitCast(sym, to: type)
        }

        guard let copyInfo = load("IOPSCopyPowerSourcesInfo", IOPSCopyPowerSourcesInfoType.self),
              let copyList = load("IOPSCopyPowerSourcesList", IOPSCopyPowerSourcesListType.self),
              let copyDesc = load("IOPSCopyPowerSourcesDescription", IOPSCopyPowerSourcesDescriptionType.self) else {
            return nil
        }

        guard let info = copyInfo()?.takeRetainedValue() else { return nil }
        guard let list = copyList(info)?.takeRetainedValue() as NSArray? else { return nil }

        for item in list {
            guard let desc = copyDesc(info, item as CFTypeRef)?.takeRetainedValue() as NSDictionary? else {
                continue
            }

            let timeToEmpty = (desc["TimeToEmpty"] as? NSNumber)?.intValue
            let timeToFull = (desc["TimeToFullCharge"] as? NSNumber)?.intValue

            return PowerSourceEstimate(
                timeToEmptyMinutes: normalizeEstimateMinutes(timeToEmpty),
                timeToFullMinutes: normalizeEstimateMinutes(timeToFull)
            )
        }

        return nil
    }

    private static func normalizeEstimateMinutes(_ value: Int?) -> Int? {
        guard let value else { return nil }
        return value >= 0 ? value : nil
    }

    private static func detectJailbreak() -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        let paths = [
            "/Applications/Cydia.app",
            "/Library/MobileSubstrate/MobileSubstrate.dylib",
            "/bin/bash",
            "/usr/sbin/sshd",
            "/etc/apt",
            "/private/var/lib/apt/"
        ]

        if paths.contains(where: { FileManager.default.fileExists(atPath: $0) }) {
            return true
        }

        let testPath = "/private/\(UUID().uuidString)"
        do {
            try "jailbreak-test".write(toFile: testPath, atomically: true, encoding: .utf8)
            try FileManager.default.removeItem(atPath: testPath)
            return true
        } catch {
            return false
        }
        #endif
    }

    private static func describeBatteryState(_ s: UIDevice.BatteryState) -> String {
        switch s {
        case .unknown: return "Unknown"
        case .unplugged: return "Unplugged"
        case .charging: return "Charging"
        case .full: return "Full"
        @unknown default: return "Unknown"
        }
    }

    private static func describeThermal(_ t: ProcessInfo.ThermalState) -> String {
        switch t {
        case .nominal: return "Normal"
        case .fair: return "Slightly warm"
        case .serious: return "Warm"
        case .critical: return "Hot"
        @unknown default: return "Unknown"
        }
    }

    private static func formatDuration(_ seconds: TimeInterval) -> String {
        if !seconds.isFinite || seconds <= 0 { return "Estimating…" }
        let s = Int(seconds.rounded())
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m \(sec)s" }
        return "\(sec)s"
    }

    // MARK: - BackgroundTasks
    func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskId, using: nil) { task in
            self.handleAppRefresh(task: task as! BGAppRefreshTask)
        }

        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.processingTaskId, using: nil) { task in
            self.handleProcessing(task: task as! BGProcessingTask)
        }
    }

    func scheduleBackgroundTasks() {
        scheduleBackgroundRefresh()
        scheduleProcessing()
    }

    private func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func scheduleProcessing() {
        let request = BGProcessingTaskRequest(identifier: Self.processingTaskId)
        request.requiresNetworkConnectivity = false
        request.requiresExternalPower = false
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func handleAppRefresh(task: BGAppRefreshTask) {
        scheduleBackgroundTasks()
        task.expirationHandler = { task.setTaskCompleted(success: false) }
        refreshNow()
        task.setTaskCompleted(success: true)
    }

    private func handleProcessing(task: BGProcessingTask) {
        scheduleBackgroundTasks()
        task.expirationHandler = { task.setTaskCompleted(success: false) }
        refreshNow()
        task.setTaskCompleted(success: true)
    }

    private func beginBackgroundTaskIfPossible() {
        endBackgroundTaskIfNeeded()
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "BatteryMonitor") { [weak self] in
            self?.endBackgroundTaskIfNeeded()
        }
    }

    private func endBackgroundTaskIfNeeded() {
        if bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }
    }
}
