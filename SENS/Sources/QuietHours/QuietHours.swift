//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK
import UserNotifications

/// The hours in which notifications arrive without a sound. They belong to the phone, not to an account.
nonisolated struct QuietHours: Codable, Equatable {
    var isOn = false
    /// In minutes after midnight, on the clock of the place where the phone is.
    var start = 22 * 60
    var end = 8 * 60
    var letsCallsAndMentionsThrough = true
    
    func contains(_ date: Date, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        guard isOn else { return false }
        let time = calendar.minutesAfterMidnight(of: date)
        return start <= end ? (start..<end).contains(time) : time >= start || time < end
    }
    
    /// Whether the phone rings for a call, instead of showing it like a message.
    func letsCallsRing(at date: Date = .now) -> Bool {
        letsCallsAndMentionsThrough || !contains(date)
    }
    
    /// Only calls that ring and messages that name the member. A call or an "@room" for a whole room waits like any message.
    func letsThrough(_ item: NotificationItemProxyProtocol) -> Bool {
        letsCallsAndMentionsThrough && (item.isRingingCall || item.namesReceiver)
    }
}

// MARK: - Notifications

nonisolated extension QuietHours {
    /// Everything that the notification extension delivers goes through here, so that what it couldn't read is quiet too.
    static func applied(to contentHandler: @escaping @Sendable (UNNotificationContent) -> Void) -> @Sendable (UNNotificationContent) -> Void {
        { contentHandler(saved().applied(to: $0)) }
    }
    
    /// The notification as it may arrive now. A quiet one waits in the list without lighting up the screen.
    func applied(to content: UNNotificationContent, at date: Date = .now) -> UNNotificationContent {
        // iOS shows nothing for a notification without a text, and that has to stay so.
        guard contains(date), !content.comesThroughQuietHours, !(content.title.isEmpty && content.body.isEmpty),
              let quietContent = content.mutableCopy() as? UNMutableNotificationContent else { return content }
        quietContent.sound = nil
        quietContent.interruptionLevel = .passive
        return quietContent
    }
}

nonisolated extension UNNotificationContent {
    fileprivate static let comesThroughQuietHoursKey = "sens_comes_through_quiet_hours"
    
    var comesThroughQuietHours: Bool {
        userInfo[Self.comesThroughQuietHoursKey] as? Bool ?? false
    }
}

nonisolated extension UNMutableNotificationContent {
    func setComesThroughQuietHours(_ comesThrough: Bool) {
        userInfo[Self.comesThroughQuietHoursKey] = comesThrough
    }
}

private nonisolated extension NotificationItemProxyProtocol {
    var isRingingCall: Bool {
        guard case .timeline(let event) = event,
              case .messageLike(let content) = try? event.content(),
              case .rtcNotification(let type, _, _) = content else { return false }
        return type == .ring
    }
    
    /// Element's `hasMention` alone is also true for "@room". It's false if the member switched mentions off.
    var namesReceiver: Bool {
        guard hasMention, let item = (self as? NotificationItemProxy)?.notificationItem,
              let message = try? JSONDecoder().decode(MessageWithMentions.self, from: Data(item.rawEvent.utf8)) else { return false }
        return message.content.mentions?.userIDs?.contains(receiverID) == true
    }
}

private nonisolated struct MessageWithMentions: Decodable {
    struct Content: Decodable {
        enum CodingKeys: String, CodingKey { case mentions = "m.mentions" }
        let mentions: Mentions?
    }
    
    struct Mentions: Decodable {
        enum CodingKeys: String, CodingKey { case userIDs = "user_ids" }
        let userIDs: [String]?
    }
    
    let content: Content
}

// MARK: - Storage

nonisolated extension QuietHours {
    static var folder: URL {
        .appGroupContainerDirectory.appending(components: "Library", "Application Support", directoryHint: .isDirectory)
    }
    
    static func saved(in folder: URL = folder) -> QuietHours {
        guard let data = try? Data(contentsOf: file(in: folder)) else { return QuietHours() }
        return (try? JSONDecoder().decode(QuietHours.self, from: data)) ?? QuietHours()
    }
    
    func save(in folder: URL = folder) throws {
        try FileManager.default.createDirectoryIfNeeded(at: folder)
        // A phone that installs an update at night restarts and stays locked until morning. The app's other
        // settings can't be read until then, so this file has no protection. It holds nothing private.
        try JSONEncoder().encode(self).write(to: Self.file(in: folder), options: [.atomic, .noFileProtection])
    }
    
    private static func file(in folder: URL) -> URL {
        folder.appending(component: "quiet-hours.json")
    }
}

// MARK: - Times

nonisolated extension Calendar {
    func minutesAfterMidnight(of date: Date) -> Int {
        component(.hour, from: date) * 60 + component(.minute, from: date)
    }
    
    /// The time as a date picker needs it, on a day on which the clocks don't change.
    func date(minutesAfterMidnight minutes: Int) -> Date {
        let day = Date(timeIntervalSinceReferenceDate: 0)
        return date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day
    }
    
    /// The time as a date picker writes it.
    func timeText(minutesAfterMidnight minutes: Int, locale: Locale = .autoupdatingCurrent) -> String {
        // `Date.formatted` leaves out the zero of "08:00", also where the language writes it.
        let formatter = DateFormatter()
        formatter.calendar = self
        formatter.timeZone = timeZone
        formatter.locale = locale
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date(minutesAfterMidnight: minutes))
    }
}
