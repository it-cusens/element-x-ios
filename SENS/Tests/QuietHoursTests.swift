//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing
import UserNotifications

struct QuietHoursTests {
    private let quietHours = QuietHours(isOn: true)
    private let night = Calendar.current.date(minutesAfterMidnight: 23 * 60)
    private let day = Calendar.current.date(minutesAfterMidnight: 12 * 60)
    
    // MARK: - Times
    
    @Test("Without a choice of the member's, no hour is quiet, and 22:00 to 8:00 is suggested")
    func initialState() {
        #expect(!QuietHours().contains(night))
        #expect(QuietHours().start == 22 * 60)
        #expect(QuietHours().end == 8 * 60)
        #expect(QuietHours().letsCallsAndMentionsThrough)
    }
    
    @Test("The night is quiet across midnight, from the first minute up to the last",
          arguments: [("21:59", false), ("22:00", true), ("23:59", true), ("00:00", true), ("07:59", true), ("08:00", false), ("12:00", false)])
    func acrossMidnight(time: String, isQuiet: Bool) throws {
        #expect(try quietHours.contains(instant("2026-12-23T\(time):00+02:00"), calendar: calendar("Europe/Bucharest")) == isQuiet)
    }
    
    @Test("Hours within one day are quiet too",
          arguments: [("12:59", false), ("13:00", true), ("14:59", true), ("15:00", false), ("00:00", false)])
    func withinOneDay(time: String, isQuiet: Bool) throws {
        let quietHours = QuietHours(isOn: true, start: 13 * 60, end: 15 * 60)
        #expect(try quietHours.contains(instant("2026-12-23T\(time):00+02:00"), calendar: calendar("Europe/Bucharest")) == isQuiet)
    }
    
    @Test("The same time twice makes nothing quiet")
    func sameTimes() {
        let quietHours = QuietHours(isOn: true, start: 23 * 60, end: 23 * 60)
        #expect(!quietHours.contains(night))
        #expect(!quietHours.contains(day))
    }
    
    @Test("The clock of the place where the phone is counts",
          arguments: [("Europe/Bucharest", true), ("Europe/Brussels", true), ("Europe/London", false), ("America/New_York", false), ("Asia/Tokyo", true)])
    func timeZones(place: String, isQuiet: Bool) throws {
        // 23:30 in Bucharest, 22:30 in Brussels, 21:30 in London, 16:30 in New York, 6:30 in Tokyo.
        #expect(try quietHours.contains(instant("2026-12-23T23:30:00+02:00"), calendar: calendar(place)) == isQuiet)
    }
    
    @Test("The nights in which the clocks change start and end at the chosen times", arguments: [
        ClockChange(start: "2027-03-27T20:00:00Z", change: "2027-03-28T01:00:00Z", end: "2027-03-28T05:00:00Z", hours: 9),
        ClockChange(start: "2026-10-24T19:00:00Z", change: "2026-10-25T01:00:00Z", end: "2026-10-25T06:00:00Z", hours: 11)
    ])
    func summerTime(night: ClockChange) throws {
        let (start, change, end) = try (instant(night.start), instant(night.change), instant(night.end))
        let calendar = try calendar("Europe/Bucharest")
        #expect(end.timeIntervalSince(start) == night.hours * 3600)
        #expect(calendar.timeZone.nextDaylightSavingTimeTransition(after: start) == change)
        
        #expect(!quietHours.contains(start - 1, calendar: calendar))
        for time in stride(from: start, to: end, by: 60) {
            #expect(quietHours.contains(time, calendar: calendar))
        }
        #expect(!quietHours.contains(end, calendar: calendar))
    }
    
    @Test("The date picker shows and returns every minute of the day", arguments: ["Europe/Bucharest", "America/New_York", "Australia/Sydney"])
    func datePicker(place: String) throws {
        let calendar = try calendar(place)
        for minutes in 0..<24 * 60 {
            #expect(calendar.minutesAfterMidnight(of: calendar.date(minutesAfterMidnight: minutes)) == minutes)
        }
    }
    
    @Test("The explanation writes the times like the date picker, in both languages", arguments: ["ro_RO", "en_RO", "en_GB"])
    func timeText(language: String) throws {
        let calendar = try calendar("Europe/Bucharest")
        let locale = Locale(identifier: language)
        #expect(calendar.timeText(minutesAfterMidnight: 8 * 60, locale: locale) == "08:00")
        #expect(calendar.timeText(minutesAfterMidnight: 22 * 60, locale: locale) == "22:00")
        #expect(calendar.timeText(minutesAfterMidnight: 5, locale: locale) == "00:05")
    }
    
    // MARK: - Notifications
    
    @Test("At night a message arrives without a sound and without lighting up the screen, by day as always")
    func message() {
        let quiet = quietHours.applied(to: makeContent(), at: night)
        #expect(quiet.sound == nil)
        #expect(quiet.interruptionLevel == .passive)
        #expect(quiet.body == "Hello")
        #expect(quiet.badge == 3)
        
        let normal = quietHours.applied(to: makeContent(), at: day)
        #expect(normal.sound != nil)
        #expect(normal.interruptionLevel == .active)
    }
    
    @Test("A discarded notification stays empty, so that iOS still shows nothing")
    func discardedNotification() {
        let content = UNMutableNotificationContent()
        #expect(quietHours.applied(to: content, at: night) === content)
    }
    
    @Test("A call that rings comes through at night, one for a whole room doesn't",
          arguments: [(RtcNotificationType.ring, true), (.notification, false)])
    func call(type: RtcNotificationType, comesThrough: Bool) {
        let item = makeItem(content: .rtcNotification(notificationType: type, expirationTs: 0, callIntent: nil))
        #expect(isHeardAtNight(item) == comesThrough)
        #expect(quietHours.letsCallsRing(at: night))
    }
    
    @Test("A message that names the member comes through at night, one for everyone or for someone else doesn't", arguments: [
        (#"{ "user_ids": ["@ana:example.com", "@me:example.com"] }"#, true),
        (#"{ "user_ids": ["@ana:example.com"] }"#, false),
        (#"{ "room": true }"#, false),
        (#"{}"#, false)
    ])
    func mention(mentions: String, comesThrough: Bool) {
        #expect(isHeardAtNight(makeItem(rawContent: #"{ "body": "Hello", "m.mentions": \#(mentions) }"#)) == comesThrough)
    }
    
    @Test("A mention stays quiet at night if the member switched mentions off, and so does a message that can't be read")
    func quietMention() {
        let mention = #"{ "m.mentions": { "user_ids": ["@me:example.com"] } }"#
        #expect(isHeardAtNight(makeItem(rawContent: mention)))
        #expect(!isHeardAtNight(makeItem(rawContent: mention, hasMention: false)))
        #expect(!isHeardAtNight(makeItem(rawContent: "")))
        #expect(!isHeardAtNight(EmptyNotificationItemProxy(roomID: "!room:example.com", receiverID: "@me:example.com")))
    }
    
    @Test("What may come through is still known once the sender and the text are filled in", arguments: [true, false])
    func filledInNotification(isMention: Bool) async {
        let item = makeItem(rawContent: #"{ "m.mentions": { "user_ids": ["@me:example.com"] } }"#, hasMention: isMention)
        var content = UNMutableNotificationContent()
        content.setComesThroughQuietHours(quietHours.letsThrough(item))
        
        await makeContentBuilder().process(notificationContent: &content, notificationItem: item, mediaProvider: MediaProviderMock(.init()))
        
        #expect(content.body == "Hello")
        #expect(content.sound != nil)
        #expect(content.comesThroughQuietHours == isMention)
        #expect((quietHours.applied(to: content, at: night).sound != nil) == isMention)
    }
    
    @Test("Calls and mentions are quiet at night too if the member wants that, but not by day")
    func withoutExceptions() {
        let quietHours = QuietHours(isOn: true, letsCallsAndMentionsThrough: false)
        #expect(!quietHours.letsThrough(makeItem(content: .rtcNotification(notificationType: .ring, expirationTs: 0, callIntent: nil))))
        #expect(!quietHours.letsThrough(makeItem(rawContent: #"{ "m.mentions": { "user_ids": ["@me:example.com"] } }"#)))
        #expect(!quietHours.letsCallsRing(at: night))
        #expect(quietHours.letsCallsRing(at: day))
    }
    
    // MARK: - Storage
    
    @Test("The member's choice is kept, and an unreadable file counts as no choice")
    func save() throws {
        let folder = URL.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(QuietHours.saved(in: folder) == QuietHours())
        
        let choice = QuietHours(isOn: true, start: 21 * 60 + 30, end: 7 * 60, letsCallsAndMentionsThrough: false)
        try choice.save(in: folder)
        #expect(QuietHours.saved(in: folder) == choice)
        
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            try Data("?".utf8).write(to: file)
        }
        #expect(QuietHours.saved(in: folder) == QuietHours())
    }
    
    // MARK: - Helpers
    
    struct ClockChange {
        let start: String
        let change: String
        let end: String
        let hours: Double
    }
    
    private func instant(_ text: String) throws -> Date {
        try Date(text, strategy: .iso8601)
    }
    
    private func calendar(_ place: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: place))
        return calendar
    }
    
    private func makeContent() -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.body = "Hello"
        content.badge = 3
        content.sound = .default
        return content
    }
    
    private func makeContentBuilder() -> NotificationContentBuilder {
        let attributedStringBuilder = AttributedStringBuilder(mentionBuilder: PlainMentionBuilder(), permalinkBuilder: .mock, rendersEmoticonsAsImages: false)
        return NotificationContentBuilder(messageEventStringBuilder: .init(attributedStringBuilder: attributedStringBuilder, style: .plain),
                                          userSession: NSEUserSessionMock(.init()),
                                          isRoomJoinedByOtherAccounts: false)
    }
    
    /// What the notification extension does with an item, at 23:00.
    private func isHeardAtNight(_ item: NotificationItemProxyProtocol) -> Bool {
        let content = makeContent()
        content.setComesThroughQuietHours(quietHours.letsThrough(item))
        let delivered = quietHours.applied(to: content, at: night)
        #expect((delivered.sound != nil) == (delivered.interruptionLevel == .active))
        return delivered.sound != nil
    }
    
    private func makeItem(content: MessageLikeEventContent = .roomMessage(messageType: .text(content: .init(body: "Hello", formatted: nil)), inReplyToEventId: nil),
                          rawContent: String = "{}",
                          hasMention: Bool = true) -> NotificationItemProxy {
        let event = TimelineEventSDKMock()
        event.eventIdReturnValue = "$event"
        event.senderIdReturnValue = "@ana:example.com"
        event.timestampReturnValue = 0
        event.contentReturnValue = .messageLike(content: content)
        let item = NotificationItem(event: .timeline(event: event),
                                    rawEvent: #"{ "type": "m.room.message", "content": \#(rawContent) }"#,
                                    senderInfo: .init(displayName: "Ana", avatarUrl: nil, isNameAmbiguous: false),
                                    roomInfo: .init(displayName: "Room",
                                                    avatarUrl: nil,
                                                    canonicalAlias: nil,
                                                    topic: nil,
                                                    joinRule: nil,
                                                    joinedMembersCount: 3,
                                                    activeServiceMembersCount: 0,
                                                    serviceMembers: [],
                                                    isEncrypted: true,
                                                    isDirect: false,
                                                    isSpace: false,
                                                    isDm: false,
                                                    canSendMessage: true),
                                    isNoisy: true,
                                    hasMention: hasMention,
                                    threadId: nil,
                                    actions: nil)
        return NotificationItemProxy(notificationItem: item, receiverID: "@me:example.com", roomID: "!room:example.com")
    }
}
