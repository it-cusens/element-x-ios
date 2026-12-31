//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
@testable import ElementX
import Foundation
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing

struct SearchInRoomTests {
    private let conversation = Conversation()
    private let search: SearchInRoom
    
    init() {
        search = SearchInRoom(room: conversation.room)
    }
    
    @Test("It reads back to the first message, and lists what it finds with the newest first")
    func wholeConversation() async throws {
        conversation.pages = [[message("Ședința e joi", id: "new"), message("Bine", id: "other")],
                              [message("Bună")],
                              [message("Procesul-verbal al ședinței", id: "old")]]
        search.screenDidAppear()
        #expect(search.answer == nil)
        
        search.query = "sedinta"
        try await answer { $0.progress == .complete(unreadableCount: 0) }
        
        #expect(search.answer?.messages.map(\.id) == ["$new", "$old"])
        #expect(search.answer?.query == "sedinta")
        #expect(conversation.pages.isEmpty == true)
    }
    
    @Test("When the timeline has only the newest messages again, it reads back once more")
    func timelineBecomesShorter() async throws {
        conversation.pages = [[message("Ședință", id: "old")]]
        search.screenDidAppear()
        search.query = "sedinta"
        try await answer { $0.progress == .complete(unreadableCount: 0) }
        
        // For example when the app comes back after a long time in the background.
        conversation.pages = [[message("Ședință", id: "again")]]
        conversation.items = [message("Bună")]
        try await answer { $0.progress == .complete(unreadableCount: 0) && $0.messages.map(\.id) == ["$again"] }
    }
    
    @Test("Nothing older is loaded before there's something to look for")
    func nothingTyped() async throws {
        conversation.pages = [[message("Bună")]]
        let nothing = deferFailure(conversation.updates.eraseToAnyPublisher(), timeout: .seconds(1)) { !$0.0.isEmpty }
        search.screenDidAppear()
        search.query = "b"
        try await nothing.fulfill()
        #expect(search.answer == nil)
        
        search.query = "bun"
        try await answer { $0.messages.count == 1 }
        
        search.query = ""
        let deferred = deferFulfillment(search.observe(\.answer)) { $0 == nil }
        try await deferred.fulfill()
    }
    
    @Test("With enough results it waits until the member has scrolled down to them")
    func manyResults() async throws {
        conversation.pages = (1...10).map { page in (1...20).map { message("Salut", id: "\(page)-\($0)") } }
        search.screenDidAppear()
        search.query = "salut"
        try await answer { $0.messages.count >= 30 && $0.progress != .complete(unreadableCount: 0) }
        let loadedPages = conversation.loadedPages
        #expect(loadedPages < 10)
        try await expectNoFurtherPage()
        
        while search.answer?.progress != .complete(unreadableCount: 0) {
            let count = search.answer?.messages.count ?? 0
            search.scrolledToEnd()
            try await answer { $0.messages.count > count || $0.progress == .complete(unreadableCount: 0) }
        }
        #expect(search.answer?.messages.count == 200)
    }
    
    @Test("Without internet it says so, keeps what it has found, and goes on when asked to")
    func offline() async throws {
        conversation.pages = [[message("Salut", id: "new")], [message("Salut", id: "old")]]
        conversation.isOffline = true
        conversation.items = [message("Salut", id: "newest")]
        search.screenDidAppear()
        search.query = "salut"
        try await answer { $0.progress == .failed }
        #expect(search.answer?.messages.map(\.id) == ["$newest"])
        
        // Another word is another try.
        let loads = conversation.attempts
        search.query = "salu"
        try await answer { $0.query == "salu" && $0.progress == .failed }
        #expect(conversation.attempts > loads)
        
        conversation.isOffline = false
        search.tryAgain()
        try await answer { $0.progress == .complete(unreadableCount: 0) }
        #expect(search.answer?.messages.map(\.id) == ["$newest", "$new", "$old"])
    }
    
    @Test("It stops reading while another screen covers it, and goes on afterwards")
    func covered() async throws {
        conversation.pages = (1...100).map { _ in [message("Bună")] } + [[message("Salut", id: "old")]]
        search.screenDidAppear()
        search.query = "salut"
        try await answer { $0.progress != .reading(oldestDate: nil) }
        search.screenDidDisappear()
        try await expectNoFurtherPage(afterTheCurrentOne: true)
        #expect(search.answer?.messages.isEmpty == true)
        
        search.screenDidAppear()
        try await answer { $0.messages.map(\.id) == ["$old"] }
    }
    
    @Test("Messages without a key are counted, unless they're from before the member joined, and found as soon as the key is there")
    func unreadable() async throws {
        conversation.pages = [[timelineItem(.unableToDecrypt(msg: .unknown), id: "secret"), message("Salut", id: "other"),
                               timelineItem(.unableToDecrypt(msg: .megolmV1AesSha2(sessionId: "1", cause: .sentBeforeWeJoined)))]]
        search.screenDidAppear()
        search.query = "sedinta"
        try await answer { $0.progress == .complete(unreadableCount: 1) }
        #expect(search.answer?.messages.isEmpty == true)
        
        conversation.items = [.virtual(.timelineStart, uniqueID: .init("start")), message("Ședință", id: "secret"), message("Salut", id: "other")]
        try await answer { $0.progress == .complete(unreadableCount: 0) }
        #expect(search.answer?.messages.map(\.id) == ["$secret"])
    }
    
    @Test("A message is found by what it says, by its caption and by the name of its file")
    func texts() async {
        let event = "📅 Ședința filialei\n🕒 joi, la 19:00"
        let text = TextMessageContent(body: "Vezi **statutul**", formatted: .init(format: .html, body: "Vezi <b>statutul</b>"))
        let kinds: [MsgLikeKind] = [
            .message(content: .init(msgType: .text(content: text), body: "", isEdited: false, mentions: nil)),
            .poll(question: "Când?", kind: .disclosed, maxSelections: 1, answers: [.init(id: "1", text: "Luni"), .init(id: "2", text: "Marți")],
                  votes: [:], endTime: nil, hasBeenEdited: false),
            .poll(question: event, kind: .disclosed, maxSelections: 1,
                  answers: EventCard.Answer.allCases.map { .init(id: $0.rawValue, text: $0.words) }, votes: [:], endTime: nil, hasBeenEdited: false),
            .poll(question: "Confirmă că ai citit: „Ședința”", kind: .disclosed, maxSelections: 1,
                  answers: [.init(id: ReadConfirmation.answerID, text: "Am citit")], votes: [:], endTime: nil, hasBeenEdited: false),
            .message(content: .init(msgType: .file(content: .init(filename: "Statut.pdf", caption: "Varianta finală", formattedCaption: nil,
                                                                  source: MediaSourceSDKMock(), info: nil)), body: "", isEdited: false, mentions: nil)),
            .message(content: .init(msgType: .image(content: .init(filename: "IMG_1.jpg", caption: "La sediu", formattedCaption: nil,
                                                                   source: MediaSourceSDKMock(), info: nil)), body: "", isEdited: false, mentions: nil)),
            .redacted
        ]
        let messages = await ReadMessages().updated(with: kinds.map { timelineItem($0) }).messages
        
        #expect(messages.map(\.text) == ["La sediu", "Statut.pdf · Varianta finală", event, "Când? · Luni · Marți", "Vezi statutul"])
        #expect(messages.map(\.kind) == [.image, .file, .text, .poll, .text])
    }
    
    @Test("A reply knows its thread, and one's own message is known as such")
    func threadAndOwn() async {
        let content = TimelineItemContent.msgLike(content: .init(kind: .message(content: .init(msgType: .text(content: .init(body: "Da", formatted: nil)), body: "Da",
                                                                                               isEdited: false, mentions: nil)),
                                                                 inReplyTo: nil, threadRoot: "$root", threadSummary: nil))
        let reply = TimelineItemProxy.event(.init(item: EventTimelineItem(configuration: .init(eventID: "$1", isOwn: true, content: content)), uniqueID: .init("1")))
        let messages = await ReadMessages().updated(with: [message("Bună"), reply]).messages
        
        #expect(messages.map(\.threadRootEventID) == ["$root", nil])
        #expect(messages.map(\.isOwn) == [true, false])
    }
    
    // MARK: - Helpers
    
    private func expectNoFurtherPage(afterTheCurrentOne: Bool = false) async throws {
        let mostPages = conversation.loadedPages + (afterTheCurrentOne ? 1 : 0)
        let nothing = deferFailure(conversation.updates.eraseToAnyPublisher(), timeout: .seconds(1)) { [conversation] _ in conversation.loadedPages > mostPages }
        try await nothing.fulfill()
    }
    
    private func answer(until condition: @escaping (SearchInRoom.Answer) -> Bool) async throws {
        let deferred = deferFulfillment(search.observe(\.answer)) { $0.map(condition) == true }
        try await deferred.fulfill()
    }
    
    private func message(_ text: String, id: String = UUID().uuidString) -> TimelineItemProxy {
        timelineItem(.message(content: .init(msgType: .text(content: .init(body: text, formatted: nil)), body: text, isEdited: false, mentions: nil)), id: id)
    }
    
    private func timelineItem(_ kind: MsgLikeKind, id: String = UUID().uuidString) -> TimelineItemProxy {
        let content = TimelineItemContent.msgLike(content: .init(kind: kind, inReplyTo: nil, threadRoot: nil, threadSummary: nil))
        return .event(.init(item: EventTimelineItem(configuration: .init(eventID: "$" + id, content: content)), uniqueID: .init(id)))
    }
}

/// A conversation that is loaded page by page.
private final class Conversation {
    let room = JoinedRoomProxyMock(.init())
    /// What can still be loaded: the newest page first, and the newest message of a page first.
    var pages = [[TimelineItemProxy]]()
    var isOffline = false
    private(set) var loadedPages = 0
    /// Also the ones that failed.
    private(set) var attempts = 0
    
    /// What the timeline has, the oldest message first.
    var items = [TimelineItemProxy]() {
        didSet { publish() }
    }
    
    let updates = CurrentValueSubject<([TimelineItemProxy], TimelinePaginationState), Never>(([], .init(backward: .idle, forward: .endReached)))
    private let provider = TimelineItemProviderMock()
    
    init() {
        provider.kind = .live
        provider.updatePublisher = updates.eraseToAnyPublisher()
        publish()
        let timeline = TimelineProxyMock(.init(timelineItemProvider: provider))
        timeline.paginateBackwardsRequestSizeClosure = { [weak self] _ in self?.loadPage() ?? .success(()) }
        room.searchTimelineReturnValue = .success(timeline)
    }
    
    private func loadPage() -> Result<Void, TimelineProxyError> {
        attempts += 1
        guard !isOffline else { return .failure(.sdkError(RoomProxyMockError.generic)) }
        loadedPages += 1
        items = (pages.isEmpty ? [] : pages.removeFirst()).reversed() + items
        if pages.isEmpty { items.insert(.virtual(.timelineStart, uniqueID: .init("start")), at: 0) }
        return .success(())
    }
    
    private func publish() {
        provider.itemProxies = items
        provider.paginationState = .init(backward: .idle, forward: .endReached)
        updates.send((items, provider.paginationState))
    }
}
