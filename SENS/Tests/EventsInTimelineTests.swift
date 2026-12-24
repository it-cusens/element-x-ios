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

/// The places in Element's code where a poll becomes an event card.
struct EventsInTimelineTests {
    private let ownUserID = "@me:example.com"
    private let card = EventCard(title: "Ședința filialei", start: Date(timeIntervalSince1970: 4_102_444_800), timeZone: .romania, place: "Sediul")
    
    @Test("A poll with our field becomes a card, which Element's own form for polls can't change")
    func timelineItem() throws {
        let factory = RoomTimelineItemFactory(userID: ownUserID,
                                              attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock),
                                              stateEventStringBuilder: RoomStateEventStringBuilder(userID: ownUserID))
        let item = try #require(factory.buildTimelineItem(for: poll(), isDM: false) as? PollRoomTimelineItem)
        #expect(item.poll.eventCard == card)
        #expect(item.poll.createdByAccountOwner)
        #expect(!item.isEditable)
        #expect(!item.poll.hasEnded)
        #expect(EventAnswers(votes: item.poll.votes).coming == [ownUserID])
        #expect(item.poll.options.map(\.isSelected) == [true, false])
    }
    
    @Test("The conversation list shows the words of the card without calling it a poll")
    func conversationList() throws {
        let attributedStringBuilder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        let builder = RoomEventStringBuilder(stateEventStringBuilder: RoomStateEventStringBuilder(userID: ownUserID),
                                             messageEventStringBuilder: RoomMessageEventStringBuilder(attributedStringBuilder: attributedStringBuilder,
                                                                                                      style: .senderPrefixed),
                                             shouldPrefixSenderName: true)
        let text = try #require(builder.buildAttributedString(for: poll())).characters
        #expect(String(text).hasSuffix(": \(card.words)"))
        #expect(!String(text).contains(L10n.commonPollSummary("")))
    }
    
    @Test("A card isn't ended like a poll, and its author can only delete it before others answer")
    func menu() throws {
        let menu = try #require(makeActions(for: .mock(card, createdByAccountOwner: true)))
        #expect(!menu.actions.contains(where: \.isEndPoll))
        #expect(menu.secondaryActions.contains(.redact(isMedia: false)))
        
        let menuWithAnswers = try #require(makeActions(for: .mock(card, coming: ["@ana:example.com"], createdByAccountOwner: true)))
        #expect(!menuWithAnswers.secondaryActions.contains(.redact(isMedia: false)))
        
        let menuOfPoll = try #require(makeActions(for: .disclosed(createdByAccountOwner: true)))
        #expect(menuOfPoll.actions.contains(where: \.isEndPoll))
        #expect(menuOfPoll.secondaryActions.contains(.redact(isMedia: false)))
    }
    
    // MARK: - Private
    
    private func poll() throws -> EventTimelineItemProxy {
        let kind = MsgLikeKind.poll(question: card.words,
                                    kind: .disclosed,
                                    maxSelections: 1,
                                    answers: EventCard.Answer.allCases.map { PollAnswer(id: $0.rawValue, text: $0.words) },
                                    votes: [EventCard.Answer.coming.rawValue: [ownUserID]],
                                    endTime: nil,
                                    hasBeenEdited: false)
        let item = EventTimelineItem(configuration: .init(eventID: "$card",
                                                          sender: ownUserID,
                                                          isOwn: true,
                                                          isEditable: true,
                                                          content: .msgLike(content: .init(kind: kind, inReplyTo: nil, threadRoot: nil, threadSummary: nil))))
        let lazyProvider = try #require(item.lazyProvider as? LazyTimelineItemProviderSDKMock)
        lazyProvider.debugInfoReturnValue = try .init(model: "", originalJson: #"{"content": \#(card.content)}"#, latestEditJson: nil)
        return .init(item: item, uniqueID: .init("0"))
    }
    
    private func makeActions(for poll: Poll) -> TimelineItemMenuActions? {
        TimelineItemMenuActionProvider(timelineItem: PollRoomTimelineItem.mock(poll: poll),
                                       canCurrentUserSendMessage: true,
                                       canCurrentUserRedactSelf: true,
                                       canCurrentUserRedactOthers: false,
                                       canCurrentUserPin: true,
                                       pinnedEventIDs: [],
                                       isViewSourceEnabled: false,
                                       areThreadsEnabled: true,
                                       timelineKind: .live,
                                       emojiProvider: EmojiProvider(userSettings: .mock()))
            .makeActions()
    }
}

private extension TimelineItemMenuAction {
    var isEndPoll: Bool {
        if case .endPoll = self { true } else { false }
    }
}
