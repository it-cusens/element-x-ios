//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct EventsCardTests {
    /// Thursday, 14 January 2027, 18:30 in Romania.
    private let start = Date(timeIntervalSince1970: 1_799_944_200)
    private let now = Date(timeIntervalSince1970: 1_798_000_000)
    private let ro = Locale(identifier: "ro_RO")
    private let berlin = TimeZone(identifier: "Europe/Berlin")! // swiftlint:disable:this force_unwrapping
    
    private var card: EventCard {
        .init(title: "Ședința filialei", start: start, end: start + 90 * 60, timeZone: .romania, place: "Sediul, Str. Exemplului 1", note: "Aduceți propunerile.")
    }
    
    // MARK: - What's in the message
    
    @Test("A card reads back as it was sent, with and without the optional parts")
    func readsBack() throws {
        for card in [card, EventCard(title: "Protest", start: start, timeZone: berlin)] {
            #expect(try EventCard(question: card.words, originalJSON: message(card.content), latestEditJSON: nil) == card)
        }
    }
    
    @Test("Other apps see a poll with two answers, and its question says everything")
    func poll() throws {
        let content = try dictionary(card.content)
        let poll = try #require(content["org.matrix.msc3381.poll.start"] as? [String: Any])
        let question = try #require(poll["question"] as? [String: Any])
        #expect(question["org.matrix.msc1767.text"] as? String == """
        📅 Ședința filialei
        🕒 joi, 14 ianuarie 2027, 18:30–20:00
        📍 Sediul, Str. Exemplului 1
        📝 Aduceți propunerile.
        """)
        #expect(poll["kind"] as? String == "org.matrix.msc3381.poll.disclosed")
        #expect(poll["max_selections"] as? Int == 1)
        
        let answers = try #require(poll["answers"] as? [[String: String]])
        #expect(answers.compactMap { $0["org.matrix.msc1767.text"] } == ["Vin", "Nu pot"])
        #expect(answers.compactMap { $0["id"] } == EventCard.Answer.allCases.map(\.rawValue))
    }
    
    @Test("A change points at the card, keeps the answers and has the new details")
    func change() throws {
        var new = card
        new.place = "Biblioteca"
        let content = try dictionary(new.content(replacing: "$card"))
        #expect(content["m.relates_to"] as? [String: String] == ["rel_type": "m.replace", "event_id": "$card"])
        
        let newContent = try #require(content["m.new_content"] as? NSDictionary)
        #expect(try newContent == dictionary(new.content) as NSDictionary)
        #expect(try EventCard(question: new.words, originalJSON: message(card.content), latestEditJSON: message(new.content(replacing: "$card"))) == new)
    }
    
    @Test("Once another app has changed the poll, it's an ordinary poll, because our details are the old ones")
    func changedElsewhere() throws {
        let edit = #"{"content": {"m.new_content": {"org.matrix.msc3381.poll.start": {}}}}"#
        #expect(try EventCard(question: card.words, originalJSON: message(card.content), latestEditJSON: edit) == nil)
    }
    
    @Test("An ordinary poll isn't an event")
    func ordinaryPoll() {
        #expect(EventCard(question: "?", originalJSON: #"{"content": {"org.matrix.msc3381.poll.start": {}}}"#, latestEditJSON: nil) == nil)
        #expect(EventCard(question: "?", originalJSON: nil, latestEditJSON: nil) == nil)
        
        let answers = EventCard.Answer.allCases.map { (id: $0.rawValue, text: $0.words) }
        #expect(EventCard.isEvent(answers: answers))
        #expect(!EventCard.isEvent(answers: [("1", "Vin"), ("2", "Nu pot")]))
        #expect(!EventCard.isEvent(answers: answers + [("3", "Poate")]))
        #expect(!EventCard.isEvent(answers: [(answers[0].id, "Nu pot"), (answers[1].id, "Vin")]))
    }
    
    @Test("A poll that says something else in words shows no card, because people with another app answer the words")
    func otherWords() throws {
        let json = try message(card.content)
        var others = Array(repeating: card, count: 5)
        others[0].title = "Protest"
        others[1].start += 24 * 60 * 60
        others[2].place = "Biblioteca"
        others[3].note = "Fără propuneri."
        others[4].isCancelled = true
        for other in others {
            #expect(EventCard(question: other.words, originalJSON: json, latestEditJSON: nil) == nil)
        }
    }
    
    @Test("Details that don't make sense show no card", arguments: [
        #"{"title": " ", "start": 1799944200000}"#,
        #"{"title": "Ședință"}"#,
        #"{"title": "Ședință", "start": "joi"}"#,
        #"{"title": "Ședință", "start": -1}"#,
        #"{"title": "Ședință", "start": 9223372036854775807}"#
    ])
    func nonsense(details: String) {
        #expect(EventCard(question: "Ședință", originalJSON: #"{"content": {"eu.cusens.event": \#(details)}}"#, latestEditJSON: nil) == nil)
    }
    
    @Test("An end before the start and an unknown time zone are left out, and texts are cut")
    func repaired() {
        let title = String(repeating: "a", count: 5000)
        let details = #"{"title": "\#(title)", "start": 1799944200000, "end": 1, "time_zone": "Mars", "place": " \n", "cancelled": true}"#
        let card = EventCard(title: title, start: start, timeZone: .romania, isCancelled: true)
        #expect(EventCard(question: card.words, originalJSON: #"{"content": {"eu.cusens.event": \#(details)}}"#, latestEditJSON: nil)
            == .init(title: String(repeating: "a", count: EventCard.longestTitle), start: start, timeZone: .romania, isCancelled: true))
    }
    
    // MARK: - Words
    
    @Test("A cancelled event says so first")
    func cancelled() {
        var card = card
        card.isCancelled = true
        #expect(card.words.hasPrefix("❌ ANULAT: Ședința filialei\n"))
        #expect(card.isClosed)
    }
    
    @Test("The others hear about a new title, time or place and about cancelling, and not about a new note")
    func news() {
        var new = card
        new.note = "Aduceți și un pix."
        #expect(new.news(comparedTo: card) == nil)
        
        new.start = start + 24 * 60 * 60
        new.end = nil
        #expect(new.news(comparedTo: card)?.hasPrefix("🔄 S-a modificat: Ședința filialei\n🕒 vineri, 15 ianuarie 2027, 18:30\n📍 Sediul, Str. Exemplului 1\n") == true)
        
        new = card
        new.place = ""
        #expect(new.news(comparedTo: card)?.contains("📍 Locul nu mai este stabilit\n") == true)
        
        new = card
        new.title = "Protest"
        #expect(new.news(comparedTo: card)?.hasPrefix("🔄 S-a modificat: Ședința filialei\n📅 Protest\n🕒 joi") == true)
        
        new = card
        new.isCancelled = true
        #expect(new.news(comparedTo: card)?.hasPrefix("❌ S-a anulat: Ședința filialei, joi, 14 ianuarie 2027, 18:30–20:00.") == true)
    }
    
    @Test("Another time zone than Romania's is named")
    func zoneInWords() {
        #expect(EventCard(title: "Protest", start: start, timeZone: berlin).words == "📅 Protest\n🕒 joi, 14 ianuarie 2027, 17:30 (ora din Germania)")
    }
    
    // MARK: - Times on the card
    
    @Test("The reader's own time, day and language")
    func times() {
        #expect(card.timeText(timeZone: .romania, locale: ro, now: start) == "joi, 14 ianuarie, 18:30–20:00")
        #expect(card.timeText(timeZone: berlin, locale: ro, now: start) == "joi, 14 ianuarie, 17:30–19:00")
        #expect(card.timeText(timeZone: .romania, locale: Locale(identifier: "en_GB"), now: start) == "Thursday 14 January, 18:30–20:00")
        // Next year's events have the year.
        #expect(card.timeText(timeZone: .romania, locale: ro, now: now) == "joi, 14 ianuarie 2027, 18:30–20:00")
    }
    
    @Test("An event over several days names both")
    func severalDays() {
        var card = card
        card.end = start + 2 * 24 * 60 * 60
        #expect(card.timeText(timeZone: .romania, locale: ro, now: start) == "joi, 14 ianuarie, 18:30 – sâmbătă, 16 ianuarie, 18:30")
    }
    
    @Test("The time at the place is only there for those whose clock shows another one")
    func timeAtOrigin() {
        #expect(card.timeTextAtOrigin(comparedTo: .romania, locale: ro) == nil)
        #expect(card.timeTextAtOrigin(comparedTo: TimeZone(identifier: "Europe/Athens") ?? .gmt, locale: ro) == nil)
        #expect(card.timeTextAtOrigin(comparedTo: berlin, locale: ro) == "18:30, ora din România")
        // It's already Friday in Auckland.
        #expect(card.timeTextAtOrigin(comparedTo: TimeZone(identifier: "Pacific/Auckland") ?? .gmt, locale: ro) == "joi, 18:30, ora din România")
    }
    
    @Test("Answers close at the end, or three hours after the start")
    func closing() {
        #expect(card.closingDate == start + 90 * 60)
        #expect(EventCard(title: "Protest", start: start, timeZone: .romania).closingDate == start + 3 * 60 * 60)
        #expect(!EventCard(title: "Protest", start: .now - 60 * 60, timeZone: .romania).isClosed)
        #expect(EventCard(title: "Protest", start: .now - 4 * 60 * 60, timeZone: .romania).isClosed)
    }
    
    // MARK: - Answers
    
    @Test("The poll says who's coming and who isn't, and only polls of ours are over by themselves")
    func answers() {
        let poll = Poll.mock(card, coming: ["@ana:example.com", "@dan:example.com"], notComing: ["@eva:example.com"], ownUserID: "@dan:example.com")
        #expect(EventAnswers(votes: poll.votes)[.coming] == ["@ana:example.com", "@dan:example.com"])
        #expect(EventAnswers(votes: poll.votes)[.notComing] == ["@eva:example.com"])
        #expect(EventAnswers(votes: [:]).isEmpty)
        
        #expect(!Poll.disclosed().hasEnded)
        #expect(!Poll.mock(EventCard(title: "Protest", start: .now + 60, timeZone: .romania)).hasEnded)
        #expect(Poll.mock(EventCard(title: "Protest", start: .now - 24 * 60 * 60, timeZone: .romania)).hasEnded)
    }
    
    @Test("A card that others have answered can only be cancelled by its author, not deleted")
    func awaited() {
        let me = "@me:example.com"
        let soon = EventCard(title: "Protest", start: .now + 60, timeZone: .romania)
        #expect(!Poll.mock(soon, createdByAccountOwner: true).isAwaitedEvent)
        #expect(!Poll.mock(soon, coming: [me], ownUserID: me, createdByAccountOwner: true).isAwaitedEvent)
        #expect(Poll.mock(soon, coming: [me, "@ana:example.com"], ownUserID: me, createdByAccountOwner: true).isAwaitedEvent)
        #expect(Poll.mock(soon, coming: [me], notComing: ["@ana:example.com"], ownUserID: me, createdByAccountOwner: true).isAwaitedEvent)
        #expect(!Poll.mock(soon, coming: ["@ana:example.com"], ownUserID: me).isAwaitedEvent)
        
        var cancelled = soon
        cancelled.isCancelled = true
        #expect(!Poll.mock(cancelled, coming: ["@ana:example.com"], ownUserID: me, createdByAccountOwner: true).isAwaitedEvent)
    }
    
    @Test("The card names three people and counts the rest")
    func shortList() {
        #expect(EventAnswers.shortList(of: ["Ana", "Dan", "Eva"]) == "Ana, Dan, Eva")
        #expect(EventAnswers.shortList(of: ["Ana", "Dan", "Eva", "Ion", "Mia"]) == String(format: EventTexts["event_and_more"], "Ana, Dan, Eva", 2))
    }
    
    // MARK: - Private
    
    private func message(_ content: String) -> String {
        #"{"type": "org.matrix.msc3381.poll.start", "content": \#(content)}"#
    }
    
    private func dictionary(_ json: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }
}
