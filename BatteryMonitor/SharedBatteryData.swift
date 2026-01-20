import Foundation

enum BatteryPowerState: String, Codable {
    case unplugged
    case charging
    case full
    case unknown
}

struct SharedBatterySnapshot: Codable {
    let date: Date
    let batteryLevel: Double
    let powerState: BatteryPowerState
    let timeToEmpty: TimeInterval?
    let timeToFull: TimeInterval?
    let usesPrivateAPI: Bool
}

enum SharedBatteryStore {
    static let appGroupID = "group.com.mekabrine.BatteryMonitor"
    private static let snapshotKey = "battery.snapshot.v1"

    static func save(_ snapshot: SharedBatterySnapshot) {
        guard let defaults = UserDefaults(suiteName: appGroupID) else { return }
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: snapshotKey)
    }

    static func load() -> SharedBatterySnapshot? {
        guard let defaults = UserDefaults(suiteName: appGroupID) else { return nil }
        guard let data = defaults.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(SharedBatterySnapshot.self, from: data)
    }
}
