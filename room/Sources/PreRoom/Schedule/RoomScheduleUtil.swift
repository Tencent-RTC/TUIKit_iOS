import AtomicXCore
import Foundation

enum RoomScheduleUtil {

    static func formatDateTime(_ date: Date, timeZone: TimeZone = .current) -> String {
        formatter(key: "roomkit.schedule_date_time_pattern", timeZone: timeZone).string(from: date)
    }

    static func formatDateGroup(_ date: Date, timeZone: TimeZone = .current) -> String {
        formatter(key: "roomkit.schedule_date_group_pattern", timeZone: timeZone).string(from: date)
    }

    static func formatPickerDate(_ value: String, timeZoneValue: String) -> String {
        let date = RoomScheduleUtil.date(value, hour: 12, minute: 0, timeZoneValue: timeZoneValue)
        return formatter(key: "roomkit.schedule_picker_date_pattern", timeZone: RoomScheduleUtil.timeZone(timeZoneValue)).string(from: date)
    }

    static func formatTime(_ date: Date, timeZone: TimeZone = .current) -> String {
        formatter(key: "roomkit.schedule_time_pattern", timeZone: timeZone).string(from: date)
    }

    static func formatDuration(_ totalMinutes: Int) -> String {
        let safeMinutes = max(0, totalMinutes)
        let hours = safeMinutes / 60
        let minutes = safeMinutes % 60
        let hourKey = hours == 1 ? "roomkit.schedule_duration_hour" : "roomkit.schedule_duration_hours"
        let hourText = RoomKitResources.localizedFormat(hourKey, String(hours))
        let minuteText = RoomKitResources.localizedFormat("roomkit.schedule_duration_minutes", String(minutes))
        if hours == 0 { return minuteText }
        if minutes == 0 { return hourText }
        return "\(hourText) \(minuteText)"
    }

    static func formatTimeZone(_ value: String) -> String {
        let suffix = value
            .replacingOccurrences(of: "UTC+", with: "utcp")
            .replacingOccurrences(of: "UTC-", with: "utcm")
            .replacingOccurrences(of: ":", with: "_")
        let key = "roomkit.schedule_tz_\(suffix)"
        let localized = RoomKitResources.localizedString(key)
        return localized == key ? value : localized
    }

    static func formatRoomID(_ roomID: String) -> String {
        let raw = roomID.filter { !$0.isWhitespace }
        return stride(from: 0, to: raw.count, by: 3).map { offset in
            let start = raw.index(raw.startIndex, offsetBy: offset)
            let end = raw.index(start, offsetBy: 3, limitedBy: raw.endIndex) ?? raw.endIndex
            return String(raw[start..<end])
        }.joined(separator: " ")
    }

    @MainActor static func invitationText(_ roomInfo: RoomInfo, roomID: String) -> String {
        let separator = RoomKitResources.localizedString("roomkit.schedule_label_separator")
        var lines = [
            "\(RoomKitResources.localizedString("roomkit.pre_room_meeting_name"))\(separator)\(roomInfo.roomName)",
            "\(RoomKitResources.localizedString("roomkit.schedule_start_time"))\(separator)\(formatDateTime(Date(timeIntervalSince1970: TimeInterval(roomInfo.scheduledStartTime))))",
            "\(RoomKitResources.localizedString("roomkit.room_info.room_id"))\(separator)\(formatRoomID(roomInfo.roomID.isEmpty ? roomID : roomInfo.roomID))",
        ]
        if let password = roomInfo.password, !password.isEmpty {
            lines.append("\(RoomKitResources.localizedString("roomkit.schedule_password"))\(separator)\(password)")
        }
        if let shareLink = RoomKitManagerImpl.instance?.shareLinkFor(roomID: roomInfo.roomID.isEmpty ? roomID : roomInfo.roomID),
           !shareLink.isEmpty {
            lines.append("\(RoomKitResources.localizedString("roomkit.invitation_link"))\(separator)\(shareLink)")
        }
        return lines.joined(separator: "\n")
    }

    private static func formatter(key: String, timeZone: TimeZone) -> DateFormatter {
        let pattern = RoomKitResources.localizedString(key)
        let formatter = DateFormatter()
        let needsChineseWeekday = pattern.contains("E") && RoomKitResources.language == .simplifiedChinese
        formatter.locale = Locale(identifier: needsChineseWeekday ? "zh_CN" : "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = pattern
        return formatter
    }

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

    static func hourAndMinute(_ date: Date, timeZoneValue: String) -> (hour: Int, minute: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone(timeZoneValue)
        return (calendar.component(.hour, from: date), calendar.component(.minute, from: date))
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
