import AtomicXCore
import Foundation

enum ScheduleTime {

    static let durationOptions = [15, 30, 45, 60, 120, 180]
    static let timeZones = [
        "UTC-12:00", "UTC-11:00", "UTC-10:00", "UTC-09:00", "UTC-08:00", "UTC-07:00",
        "UTC-06:00", "UTC-05:00", "UTC-04:00", "UTC-03:00", "UTC-02:00", "UTC-01:00",
        "UTC+00:00", "UTC+01:00", "UTC+02:00", "UTC+03:00", "UTC+04:00", "UTC+05:00",
        "UTC+05:30", "UTC+06:00", "UTC+07:00", "UTC+08:00", "UTC+09:00", "UTC+10:00",
        "UTC+11:00", "UTC+12:00",
    ]

    static func defaultStartTime(now: Date = Date(), timeZone: TimeZone = .current) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let adjusted = now.addingTimeInterval(5 * 60)
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: adjusted)
        let minute = (components.minute ?? 0) / 5 * 5
        return calendar.date(bySettingHour: components.hour ?? 0, minute: minute, second: 0, of: adjusted) ?? adjusted
    }

    static func timeZone(_ value: String) -> TimeZone {
        TimeZone(identifier: value.replacingOccurrences(of: "UTC", with: "GMT")) ?? .current
    }

    static func currentTimeZoneValue(timeZone: TimeZone = .current, date: Date = Date()) -> String {
        let totalMinutes = timeZone.secondsFromGMT(for: date) / 60
        let sign = totalMinutes < 0 ? "-" : "+"
        let absoluteMinutes = abs(totalMinutes)
        return String(format: "UTC%@%02d:%02d", sign, absoluteMinutes / 60, absoluteMinutes % 60)
    }

    static func dateValue(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func dateOptions(now: Date = Date(), timeZone: TimeZone = .current) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now) ?? now
        return (0..<14).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: start).map { dateValue($0, timeZone: timeZone) }
        }
    }

    static func date(_ value: String, hour: Int, minute: Int, timeZoneValue: String) -> Date {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return Date() }
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = timeZone(timeZoneValue)
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        components.hour = hour
        components.minute = minute
        return components.date ?? Date()
    }

    static func hour(_ date: Date, timeZoneValue: String) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone(timeZoneValue)
        return calendar.component(.hour, from: date)
    }

    static func minute(_ date: Date, timeZoneValue: String) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone(timeZoneValue)
        return calendar.component(.minute, from: date)
    }

    static func durationMinutes(startSeconds: Int, endSeconds: Int) -> Int {
        max(0, endSeconds - startSeconds) / 60
    }

    static func modifyFlags(original: RoomInfo, roomName: String, startTime: Int, endTime: Int) -> ScheduleRoomOptions.ModifyFlag {
        var flags: ScheduleRoomOptions.ModifyFlag = []
        if roomName != original.roomName { flags.insert(.roomName) }
        if startTime != original.scheduledStartTime { flags.insert(.scheduleStartTime) }
        if endTime != original.scheduledEndTime { flags.insert(.scheduleEndTime) }
        return flags
    }
}
