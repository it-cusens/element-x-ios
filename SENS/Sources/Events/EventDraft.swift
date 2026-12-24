//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// An event as it's typed into the form.
nonisolated struct EventDraft: Equatable {
    var title = ""
    /// Moving the start moves the end too.
    var start: Date {
        didSet { end += start.timeIntervalSince(oldValue) }
    }
    
    var hasEnd = false
    var end: Date
    var place = ""
    var isOnline = false
    /// As the member typed or pasted it.
    var link = ""
    var note = ""
    /// The clock that the form shows.
    let timeZone: TimeZone
    
    /// The card to send, once there's a title, and a link if it's online.
    var card: EventCard? {
        let title = title.shortened(to: EventCard.longestTitle)
        guard !title.isEmpty, !isOnline || MeetingLink.find(in: link) != nil else { return nil }
        // Where the clock is the same as in Romania, nobody has to know that the author is somewhere else.
        let isRomanianTime = timeZone.secondsFromGMT(for: start) == TimeZone.romania.secondsFromGMT(for: start)
        return EventCard(title: title,
                         start: start,
                         end: hasEnd && end > start ? end : nil,
                         timeZone: isRomanianTime ? .romania : timeZone,
                         place: place.shortened(to: EventCard.longestPlace),
                         link: isOnline ? MeetingLink.find(in: link) : nil,
                         note: note.shortened(to: EventCard.longestNote))
    }
    
    /// Whose time the form uses, unless it's both Romania's and this phone's.
    var timeZoneName: String? {
        let card = EventCard(title: title, start: start, timeZone: timeZone)
        return card.otherTimeZoneName(comparedTo: .romania) ?? card.otherTimeZoneName()
    }
    
    /// A new event, tomorrow at 18:00.
    init(now: Date = .now, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        start = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        end = start.addingTimeInterval(60 * 60)
        self.timeZone = timeZone
    }
    
    init(_ card: EventCard) {
        title = card.title
        start = card.start
        hasEnd = card.end != nil
        end = card.end ?? max(card.start, .now).addingTimeInterval(60 * 60)
        place = card.place
        isOnline = card.link != nil
        link = card.link?.absoluteString ?? ""
        note = card.note
        timeZone = card.timeZone
    }
}
