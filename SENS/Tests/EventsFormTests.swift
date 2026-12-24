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

final class EventsFormTests {
    private struct SentMessage {
        let type: String
        let content: [String: Any]
    }
    
    private let roomID = "!room:example.com"
    private let events: EventCards
    private var sent: [SentMessage] = []
    private var attempts = 0
    /// The message with this number isn't sent.
    private var failingMessage: Int?
    
    private let card = EventCard(title: "Ședința filialei", start: Date(timeIntervalSince1970: 4_102_444_800), timeZone: .romania, place: "Sediul",
                                 link: "https://meet.example.com/abc", note: "Cu actele.")
    
    init() {
        let client = ClientSDKMock()
        let room = RoomSDKMock()
        events = EventCards(client: client)
        client.getRoomRoomIdReturnValue = room
        room.sendRawEventTypeContentRequestConfigOverrideClosure = { [weak self] type, content, _ in
            try self?.send(type: type, content: content)
            return "$new"
        }
    }
    
    // MARK: - A new event
    
    @Test("A new event starts tomorrow at 18:00 and has no end")
    func newDraft() throws {
        let berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
        // 23:30 in Berlin, so it's already the next day in Romania.
        var draft = EventDraft(now: Date(timeIntervalSince1970: 1_799_879_400), timeZone: berlin)
        #expect(draft.card == nil)
        
        draft.title = " Protest\n"
        #expect(draft.card == EventCard(title: "Protest", start: Date(timeIntervalSince1970: 1_799_946_000), timeZone: berlin))
        #expect(draft.timeZoneName != nil)
    }
    
    @Test("Where the clock is the same as in Romania, the card doesn't say where its author is")
    func newDraftInAthens() throws {
        var draft = try EventDraft(timeZone: #require(TimeZone(identifier: "Europe/Athens")))
        draft.title = "Protest"
        #expect(draft.card?.timeZone == .romania)
    }
    
    @Test("Moving the start moves the end")
    func moveStart() {
        var draft = EventDraft(card)
        draft.hasEnd = true
        draft.start += 24 * 60 * 60
        #expect(draft.card?.end == card.start + 25 * 60 * 60)
    }
    
    @Test("A new event is sent once it has a title")
    func send() async throws {
        let form = EventForm(events: events, roomID: roomID)
        #expect(!form.canSend)
        #expect(!form.hasChanges)
        await form.send()
        #expect(sent.isEmpty)
        
        form.draft.title = "Protest"
        #expect(form.canSend)
        await form.send()
        #expect(sent.map(\.type) == ["org.matrix.msc3381.poll.start"])
        #expect(try #require(sent.first).content["m.relates_to"] == nil)
        #expect(form.isFinished)
        #expect(form.alertInfo == nil)
    }
    
    @Test("An event that wasn't sent stays in the form")
    func sendOffline() async {
        failingMessage = 0
        let form = EventForm(events: events, roomID: roomID)
        form.draft.title = "Protest"
        await form.send()
        #expect(form.alertInfo?.id == .notSent)
        #expect(!form.isFinished)
        #expect(form.draft.title == "Protest")
        #expect(form.canSend)
    }
    
    @Test("An online event needs a link, and sends it once more as a message that notifies nobody")
    func sendOnline() async throws {
        let form = EventForm(events: events, roomID: roomID)
        form.draft.title = "Protest"
        form.draft.link = "meet.example.com/abc"
        #expect(form.draft.card?.link == nil)
        
        form.draft.isOnline = true
        #expect(form.draft.card?.link == "https://meet.example.com/abc")
        form.draft.link = "Meet"
        #expect(!form.canSend)
        
        form.draft.link = "meet.example.com/abc"
        await form.send()
        #expect(sent.map(\.type) == ["org.matrix.msc3381.poll.start", "m.room.message"])
        let notice = try #require(sent.last?.content)
        #expect(notice["msgtype"] as? String == "m.notice")
        #expect(notice["body"] as? String == "💻 Linkul pentru „Protest”: https://meet.example.com/abc")
        #expect(form.isFinished)
    }
    
    @Test("If only the link isn't sent once more, the event is there all the same")
    func sendLinkOffline() async {
        failingMessage = 1
        let form = EventForm(events: events, roomID: roomID)
        form.draft = EventDraft(card)
        await form.send()
        #expect(attempts == 2)
        #expect(sent.map(\.type) == ["org.matrix.msc3381.poll.start"])
        #expect(form.isFinished)
        #expect(form.alertInfo == nil)
    }
    
    // MARK: - Changing
    
    @Test("The end that's suggested for a meeting that has begun isn't over yet")
    func addEndLate() {
        var draft = EventDraft(EventCard(title: "Protest", start: .now - 2 * 60 * 60, timeZone: .romania))
        #expect(draft.card?.end == nil)
        draft.hasEnd = true
        #expect(draft.card?.isClosed == false)
    }
    
    @Test("A new place changes the card and tells the others, with a mention for those who are coming")
    func changePlace() async throws {
        let form = form()
        #expect(!form.canSend)
        
        form.draft.place = "Biblioteca"
        await form.send()
        #expect(sent.map(\.type) == ["org.matrix.msc3381.poll.start", "m.room.message"])
        #expect(sent.first?.content["m.relates_to"] as? [String: String] == ["rel_type": "m.replace", "event_id": "$card"])
        
        let news = try #require(sent.last?.content)
        #expect((news["body"] as? String)?.contains("📍 Biblioteca") == true)
        #expect(news["m.mentions"] as? [String: [String]] == ["user_ids": ["@ana:example.com"]])
        #expect(news["m.relates_to"] as? [String: [String: String]] == ["m.in_reply_to": ["event_id": "$card"]])
        #expect(form.isFinished)
    }
    
    @Test("A new note changes the card without another message")
    func changeNote() async {
        let form = form()
        form.draft.note = "Fără acte."
        await form.send()
        #expect(sent.map(\.type) == ["org.matrix.msc3381.poll.start"])
        #expect(form.isFinished)
    }
    
    @Test("Cancelling leaves out what was typed before, and tells the others")
    func cancel() async throws {
        let form = form()
        form.draft.title = "Alt titlu"
        await form.cancelEvent()
        #expect(sent.map(\.type) == ["org.matrix.msc3381.poll.start", "m.room.message"])
        
        let newContent = try #require(sent.first?.content["m.new_content"] as? [String: Any])
        let details = try #require(newContent["eu.cusens.event"] as? [String: Any])
        #expect(details["cancelled"] as? Bool == true)
        #expect(details["title"] as? String == card.title)
        #expect((sent.last?.content["body"] as? String)?.hasPrefix("❌ S-a anulat: Ședința filialei") == true)
        #expect(form.isFinished)
    }
    
    @Test("If the message to the others isn't sent, sending again sends both")
    func changeOffline() async {
        failingMessage = 1
        let form = form()
        form.draft.place = "Biblioteca"
        await form.send()
        #expect(sent.map(\.type) == ["org.matrix.msc3381.poll.start"])
        #expect(form.alertInfo?.id == .notSent)
        #expect(!form.isFinished)
        
        failingMessage = nil
        await form.send()
        #expect(sent.map(\.type) == ["org.matrix.msc3381.poll.start", "org.matrix.msc3381.poll.start", "m.room.message"])
        #expect(form.isFinished)
    }
    
    @Test("Closing the form asks first if something was typed")
    func close() {
        let unchanged = form()
        unchanged.close()
        #expect(unchanged.alertInfo == nil)
        #expect(unchanged.isFinished)
        
        let form = form()
        form.draft.place = "Biblioteca"
        form.close()
        #expect(form.alertInfo?.id == .discarding)
        #expect(!form.isFinished)
        
        form.alertInfo?.secondaryButton?.action?()
        #expect(form.isFinished)
    }
    
    @Test("Only event cards open this form, and the member isn't mentioned in their own message")
    func openForPoll() throws {
        let clientProxy = ClientProxyMock(.init(userID: "@me:example.com", eventCards: events))
        #expect(EventForm(changing: .disclosed(), eventID: "$poll", clientProxy: clientProxy, roomID: roomID) == nil)
        
        let poll = Poll.mock(card, coming: ["@ana:example.com", "@me:example.com"], notComing: ["@dan:example.com"])
        let form = try #require(EventForm(changing: poll, eventID: "$card", clientProxy: clientProxy, roomID: roomID))
        #expect(form.original?.comingUserIDs == ["@ana:example.com"])
        #expect(form.draft.card == card)
    }
    
    // MARK: - Private
    
    private func form() -> EventForm {
        EventForm(events: events, roomID: roomID, original: .init(eventID: "$card", card: card, comingUserIDs: ["@ana:example.com"]))
    }
    
    private func send(type: String, content: String) throws {
        attempts += 1
        if sent.count == failingMessage {
            throw ClientError.Generic(msg: "Offline", details: nil)
        }
        let content = try #require(JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any])
        sent.append(.init(type: type, content: content))
    }
}
