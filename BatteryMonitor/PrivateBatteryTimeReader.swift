import Foundation
import IOKit.ps

enum PrivateBatteryTimeReader {
    static func fetchEstimates() -> (timeToEmpty: TimeInterval?, timeToFull: TimeInterval?) {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return (nil, nil)
        }
        guard let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return (nil, nil)
        }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeRetainedValue() as? [String: Any] else {
                continue
            }

            let timeToEmpty = Self.minutesValue(description[kIOPSTimeToEmptyKey as String])
            let timeToFull = Self.minutesValue(description[kIOPSTimeToFullChargeKey as String])

            if timeToEmpty != nil || timeToFull != nil {
                return (timeToEmpty: timeToEmpty.map { $0 * 60 },
                        timeToFull: timeToFull.map { $0 * 60 })
            }
        }

        return (nil, nil)
    }

    private static func minutesValue(_ raw: Any?) -> TimeInterval? {
        if let number = raw as? NSNumber {
            let minutes = number.intValue
            return minutes >= 0 ? TimeInterval(minutes) : nil
        }
        if let minutes = raw as? Int {
            return minutes >= 0 ? TimeInterval(minutes) : nil
        }
        return nil
    }
}
