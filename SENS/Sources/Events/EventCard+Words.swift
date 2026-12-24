//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// What goes into the conversation in words, for people without our app. Always in Romanian, whatever the language of this phone,
/// because everybody in the conversation reads the same message.
nonisolated extension EventCard {
    private static let romanian = Locale(identifier: "ro_RO")
    
    private static let cancelled = "❌ ANULAT:"
    
    /// The question of the poll. Each line starts with a picture, because Element on a computer puts all of them on one line.
    var words: String {
        var lines = [isCancelled ? "\(Self.cancelled) \(title)" : "📅 \(title)", "🕒 \(timeInWords)"]
        if !place.isEmpty {
            lines.append("📍 \(place)")
        }
        if let link {
            lines.append("💻 Online: \(link.absoluteString)")
        }
        if !note.isEmpty {
            lines.append("📝 \(note)")
        }
        return lines.joined(separator: "\n")
    }
    
    /// Whether a poll with this question says the same as this card. Otherwise people with another app would answer something else, or open
    /// another link. So whoever changes these words has to go on reading the old ones too.
    func isSaid(by question: String) -> Bool {
        let said = question.components(separatedBy: "\n")
        let words = words.components(separatedBy: "\n")
        return said.count == words.count && zip(said, words).allSatisfy { said, words in
            // The name of a time zone can be another one in the next version of iOS.
            said == words || (words == "🕒 \(timeInWords)" && words != "🕒 \(dateInWords)" && said.hasPrefix("🕒 \(dateInWords) ("))
        }
    }
    
    /// The link once more, as a message of its own, because Element's own apps show the link in a poll, but don't open it.
    var linkInWords: String? {
        link.map { "💻 Linkul pentru „\(title)”: \($0.absoluteString)" }
    }
    
    /// Tells the others that the card has changed. Nobody gets a notification about the change itself, and Element on a computer
    /// can go on showing the old words.
    /// - Returns: `nil` if nothing but the note is different.
    func news(comparedTo old: EventCard) -> String? {
        if isCancelled {
            return "❌ S-a anulat: \(title), \(timeInWords).\nDacă ai trecut evenimentul în calendar, șterge-l și de acolo."
        }
        guard title != old.title || start != old.start || end != old.end || place != old.place || link != old.link else { return nil }
        
        var lines = ["🔄 S-a modificat: \(old.title)"]
        if title != old.title {
            lines.append("📅 \(title)")
        }
        lines.append("🕒 \(timeInWords)")
        if !place.isEmpty {
            lines.append("📍 \(place)")
        } else if !old.place.isEmpty, link == nil {
            lines.append("📍 Locul nu mai este stabilit")
        }
        if let link {
            lines.append("💻 Online: \(link.absoluteString)")
            if let oldLink = old.link, oldLink != link {
                lines.append("Linkul vechi nu mai e valabil.")
            }
        } else if old.link != nil {
            lines.append("💻 Nu se mai poate participa online")
        }
        lines.append("Dacă răspunsul tău nu mai e valabil, schimbă-l. Dacă ai trecut evenimentul în calendar, modifică-l și acolo.")
        return lines.joined(separator: "\n")
    }
    
    /// Another time zone than Romania's is named.
    private var timeInWords: String {
        guard let zoneName = otherTimeZoneName(comparedTo: .romania, locale: Self.romanian) else { return dateInWords }
        return "\(dateInWords) (\(zoneName))"
    }
    
    /// For example "joi, 14 ianuarie 2027, 18:30–20:00".
    private var dateInWords: String {
        timeText(day: "EEEE, d MMMM yyyy", hour: "HH:mm", timeZone: timeZone, locale: Self.romanian)
    }
}

nonisolated extension EventCard.Answer {
    var words: String {
        switch self {
        case .coming: "Vin"
        case .notComing: "Nu pot"
        }
    }
}

// MARK: - Times

nonisolated extension EventCard {
    /// Day and time for the member who reads the card, in their own time zone and language. The year only if it isn't this one.
    func timeText(timeZone: TimeZone = .current, locale: Locale = .autoupdatingCurrent, now: Date = .now) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let isThisYear = [start, end ?? start].allSatisfy { calendar.isDate($0, equalTo: now, toGranularity: .year) }
        func format(_ template: String) -> String {
            DateFormatter.dateFormat(fromTemplate: template, options: 0, locale: locale) ?? template
        }
        return timeText(day: format(isThisYear ? "EEEEdMMMM" : "EEEEdMMMMyyyy"), hour: format("jmm"), timeZone: timeZone, locale: locale)
    }
    
    /// The time where the card was made, for a member whose clock shows another one. For example "18:30, ora din Germania", with
    /// the day if it's another one too.
    func timeTextAtOrigin(comparedTo timeZone: TimeZone = .current, locale: Locale = .autoupdatingCurrent) -> String? {
        guard let zoneName = otherTimeZoneName(comparedTo: timeZone, locale: locale) else { return nil }
        func text(_ template: String, _ timeZone: TimeZone) -> String {
            let format = DateFormatter.dateFormat(fromTemplate: template, options: 0, locale: locale) ?? template
            return start.formatted(as: format, timeZone: timeZone, locale: locale)
        }
        
        let day = text("EEEE", self.timeZone)
        let time = text("jmm", self.timeZone)
        return "\(day == text("EEEE", timeZone) ? time : "\(day), \(time)"), \(zoneName)"
    }
    
    /// The time zone of the card, if this phone's clock shows another time. For example "ora din Germania".
    func otherTimeZoneName(comparedTo timeZone: TimeZone = .current, locale: Locale = .autoupdatingCurrent) -> String? {
        self.timeZone.secondsFromGMT(for: start) == timeZone.secondsFromGMT(for: start) ? nil : zoneName(locale: locale)
    }
    
    private func timeText(day: String, hour: String, timeZone: TimeZone, locale: Locale) -> String {
        func text(_ date: Date, _ format: String) -> String {
            date.formatted(as: format, timeZone: timeZone, locale: locale)
        }
        
        let startDay = text(start, day)
        let startText = "\(startDay), \(text(start, hour))"
        guard let end else { return startText }
        
        let endDay = text(end, day)
        return endDay == startDay ? "\(startText)–\(text(end, hour))" : "\(startText) – \(endDay), \(text(end, hour))"
    }
    
    /// For example "ora din Germania".
    private func zoneName(locale: Locale) -> String {
        let name = start.formatted(as: "VVVV", timeZone: timeZone, locale: locale)
        return name.hasPrefix("Ora ") ? "o" + name.dropFirst() : name
    }
}

private nonisolated extension Date {
    func formatted(as format: String, timeZone: TimeZone, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter.string(from: self)
    }
}
