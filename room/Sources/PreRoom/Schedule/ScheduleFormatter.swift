import AtomicXCore
import Foundation

enum ScheduleFormatter {

    static func formatDateTime(_ date: Date, timeZone: TimeZone = .current) -> String {
        formatter(key: "roomkit.schedule_date_time_pattern", timeZone: timeZone).string(from: date)
    }

    static func formatDateGroup(_ date: Date, timeZone: TimeZone = .current) -> String {
        formatter(key: "roomkit.schedule_date_group_pattern", timeZone: timeZone).string(from: date)
    }

    static func formatPickerDate(_ value: String, timeZoneValue: String) -> String {
        let date = ScheduleTime.date(value, hour: 12, minute: 0, timeZoneValue: timeZoneValue)
        return formatter(key: "roomkit.schedule_picker_date_pattern", timeZone: ScheduleTime.timeZone(timeZoneValue)).string(from: date)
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

    static func invitationText(_ roomInfo: RoomInfo) -> String {
        let separator = RoomKitResources.localizedString("roomkit.schedule_label_separator")
        var lines = [
            "\(RoomKitResources.localizedString("roomkit.pre_room_meeting_name"))\(separator)\(roomInfo.roomName)",
            "\(RoomKitResources.localizedString("roomkit.schedule_start_time"))\(separator)\(formatDateTime(Date(timeIntervalSince1970: TimeInterval(roomInfo.scheduledStartTime))))",
            "\(RoomKitResources.localizedString("roomkit.invitation_room_id"))\(separator)\(formatRoomID(roomInfo.roomID))",
        ]
        if let password = roomInfo.password, !password.isEmpty {
            lines.append("\(RoomKitResources.localizedString("roomkit.schedule_password"))\(separator)\(password)")
        }
        lines.append("\(RoomKitResources.localizedString("roomkit.invitation_link"))\(separator)https://web.sdk.qcloud.com/hybrid/room/web-\(roomInfo.roomID)")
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
}
