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

/// The two lines of a thread in the list of threads. The name of whoever started it is the title above them.
struct ThreadListTests {
    @Test("The first message stands without its sender's name, the newest reply with it", arguments: Message.allCases)
    func lines(message: Message) throws {
        let item = try #require(makeItem(root: message.content, latest: message.content))
        #expect(item.rootMessageDetails.sender.displayName == "Maria Pop")
        #expect(item.rootMessageDetails.message?.string == message.words)
        #expect(item.latestMessageDetails?.message?.string == "Ion Ene: \(message.words)")
    }
    
    @Test("One's own first message has no \"You\" in front, one's own reply does")
    func ownMessages() throws {
        let item = try #require(makeItem(root: Message.text.content, latest: Message.text.content, isOwn: true))
        #expect(item.rootMessageDetails.message?.string == Message.text.words)
        #expect(item.latestMessageDetails?.message?.string == "\(L10n.commonYou): \(Message.text.words)")
    }
    
    @Test("The first message has no formatting, no links and no empty lines at its start")
    func formatting() throws {
        let body = "\n\nVezi https://cusens.eu"
        let html = FormattedBody(format: .html, body: "<p></p><p><b>Vezi</b> <a href=\"https://cusens.eu\">https://cusens.eu</a></p>")
        let item = try #require(makeItem(root: makeContent(.message(content: .init(msgType: .text(content: .init(body: body, formatted: html)),
                                                                                   body: body,
                                                                                   isEdited: false,
                                                                                   mentions: nil))),
                                         latest: nil))
        #expect(item.rootMessageDetails.message == AttributedString("Vezi https://cusens.eu"))
        #expect(item.latestMessageDetails == nil)
    }
    
    // MARK: - Helpers
    
    enum Message: CaseIterable {
        case text, picture, pictureWithText, sticker, poll, eventCard, deleted, locked
        
        private static let card = EventCard(title: "Ședința filialei", start: Date(timeIntervalSince1970: 4_102_444_800), timeZone: .romania, place: "Sediul")
        
        var words: String {
            switch self {
            case .text: "Ne vedem joi la sediu."
            case .picture: L10n.commonImage
            case .pictureWithText: "\(L10n.commonImage) - Afișul nou"
            case .sticker: L10n.commonSticker
            case .poll: L10n.commonPollSummary("Joi sau vineri?")
            case .eventCard: Self.card.words
            case .deleted: L10n.commonMessageRemoved
            case .locked: L10n.commonWaitingForDecryptionKey
            }
        }
        
        var content: TimelineItemContent {
            switch self {
            case .text: makeContent(.message(content: .init(msgType: .text(content: .init(body: words, formatted: nil)), body: words, isEdited: false, mentions: nil)))
            case .picture: makeContent(picture(caption: nil))
            case .pictureWithText: makeContent(picture(caption: "Afișul nou"))
            case .sticker: makeContent(.sticker(body: "", info: Self.info, source: MediaSourceSDKMock()))
            case .poll: makeContent(poll("Joi sau vineri?", answers: [.init(id: "1", text: "Joi"), .init(id: "2", text: "Vineri")]))
            case .eventCard: makeContent(poll(Self.card.words, answers: EventCard.Answer.allCases.map { .init(id: $0.rawValue, text: $0.words) }))
            case .deleted: makeContent(.redacted)
            case .locked: makeContent(.unableToDecrypt(msg: .unknown))
            }
        }
        
        private static let info = ImageInfo(height: nil, width: nil, mimetype: nil, size: nil, thumbnailInfo: nil, thumbnailSource: nil, blurhash: nil, isAnimated: nil)
        
        private func picture(caption: String?) -> MsgLikeKind {
            let picture = ImageMessageContent(filename: "afis.png", caption: caption, formattedCaption: nil, source: MediaSourceSDKMock(), info: nil)
            return .message(content: .init(msgType: .image(content: picture), body: caption ?? "afis.png", isEdited: false, mentions: nil))
        }
        
        private func poll(_ question: String, answers: [PollAnswer]) -> MsgLikeKind {
            .poll(question: question, kind: .disclosed, maxSelections: 1, answers: answers, votes: [:], endTime: nil, hasBeenEdited: false)
        }
    }
    
    private func makeItem(root: TimelineItemContent, latest: TimelineItemContent?, isOwn: Bool = false) -> RoomThreadListItem? {
        let service = ThreadListServiceSDKMock()
        service.itemsReturnValue = [ThreadListItem(rootEvent: makeEvent("$1", from: "Maria Pop", isOwn: isOwn, content: root),
                                                   latestEvent: latest.map { makeEvent("$2", from: "Ion Ene", isOwn: isOwn, content: $0) },
                                                   numReplies: 1)]
        service.paginationStateReturnValue = .idle(endReached: true)
        service.subscribeToItemsUpdatesListenerReturnValue = TaskHandleSDKMock()
        service.subscribeToPaginationStateUpdatesListenerReturnValue = TaskHandleSDKMock()
        
        let attributedStringBuilder = AttributedStringBuilder(mentionBuilder: PlainMentionBuilder(), permalinkBuilder: .mock)
        let builder = RoomEventStringBuilder(stateEventStringBuilder: RoomStateEventStringBuilder(userID: "@me:example.com"),
                                             messageEventStringBuilder: RoomMessageEventStringBuilder(attributedStringBuilder: attributedStringBuilder,
                                                                                                      style: .senderPrefixed),
                                             shouldPrefixSenderName: true)
        return RoomThreadListProxy(threadListService: service, eventStringBuilder: builder).itemsPublisher.value.first
    }
    
    private func makeEvent(_ id: String, from name: String, isOwn: Bool, content: TimelineItemContent) -> ThreadListItemEvent {
        ThreadListItemEvent(eventId: id,
                            timestamp: 0,
                            sender: "@\(name.lowercased().replacing(" ", with: ".")):example.com",
                            senderProfile: .ready(displayName: name, displayNameAmbiguous: false, avatarUrl: nil, status: nil, call: nil),
                            isOwn: isOwn,
                            content: content)
    }
}

private func makeContent(_ kind: MsgLikeKind) -> TimelineItemContent {
    .msgLike(content: .init(kind: kind, inReplyTo: nil, threadRoot: nil, threadSummary: nil))
}
