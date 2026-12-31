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

/// The places in Element's code where a poll becomes a request for confirmation, and where members ask for one.
struct ConfirmationsInTimelineTests {
    private let ownUserID = RoomMemberProxyMock.mockMe.userID
    private let question = ReadConfirmation.question(about: "Salut")
    
    @Test("The poll becomes a card, which Element's own form for polls can't change")
    func timelineItem() throws {
        let item = try makeTimelineItem(for: makePoll(question: question))
        #expect(item.poll.isReadConfirmation)
        #expect(!item.isEditable)
        
        let otherItem = try makeTimelineItem(for: makePoll(question: "Vii?"))
        #expect(!otherItem.poll.isReadConfirmation)
        #expect(otherItem.isEditable)
    }
    
    @Test("A changed poll has no card, because people confirmed its old words")
    func changedPoll() throws {
        let poll = makePoll(question: question, isEdited: true)
        #expect(try !makeTimelineItem(for: poll).poll.isReadConfirmation)
        #expect(try makeListText(for: poll).contains(L10n.commonPollSummary(question)))
    }
    
    @Test("The conversation list shows the words of the request without calling it a poll")
    func conversationList() throws {
        let text = try makeListText(for: makePoll(question: question))
        #expect(text.hasSuffix(": \(question)"))
        #expect(!text.contains(L10n.commonPollSummary(question)))
    }
    
    @Test("A request isn't ended like a poll, but its author can delete it")
    func menuOfRequest() throws {
        let poll = Poll.mockConfirmation(votes: ["@ana:example.com"], createdByAccountOwner: true)
        let menu = try #require(makeActions(for: PollRoomTimelineItem.mock(poll: poll)))
        #expect(menu.actions.contains(where: \.isEndPoll) == false)
        #expect(menu.secondaryActions.contains(.redact(isMedia: false)))
        #expect(menu.actions.contains(where: \.isAskForConfirmation) == false)
        
        let otherMenu = try #require(makeActions(for: PollRoomTimelineItem.mock(poll: .disclosed(createdByAccountOwner: true))))
        #expect(otherMenu.actions.contains(where: \.isEndPoll) == true)
    }
    
    @Test("Members can ask for their own messages in the conversation, not in threads and not where it isn't offered")
    func menuOfMessage() throws {
        let announcement = ReadConfirmation.Announcement(eventID: "$message", text: "Salut")
        #expect(try #require(makeActions(for: makeMessage())).actions.contains(.askForConfirmation(announcement)))
        
        #expect(makeActions(for: makeMessage(), isOffered: false)?.actions.contains(where: \.isAskForConfirmation) == false)
        #expect(makeActions(for: makeMessage(), timelineKind: .thread(rootEventID: "$root"))?.actions.contains(where: \.isAskForConfirmation) == false)
        #expect(makeActions(for: makeMessage(), timelineKind: .pinned)?.actions.contains(where: \.isAskForConfirmation) == false)
        #expect(makeActions(for: makeMessage(isOutgoing: false))?.actions.contains(where: \.isAskForConfirmation) == false)
        #expect(makeActions(for: makeMessage(isThreaded: true))?.actions.contains(where: \.isAskForConfirmation) == false)
    }
    
    @Test("The request quotes the words of a message or a picture, and no file names")
    func announcement() {
        #expect(ReadConfirmation.Announcement(makeMessage()) == .init(eventID: "$message", text: "Salut"))
        #expect(ReadConfirmation.Announcement(makePicture(caption: "Afișul nou")) == .init(eventID: "$picture", text: "Afișul nou"))
        #expect(ReadConfirmation.Announcement(makePicture(caption: nil)) == .init(eventID: "$picture", text: nil))
        #expect(ReadConfirmation.Announcement(PollRoomTimelineItem.mock(poll: .disclosed(), isOutgoing: true)) == nil)
    }
    
    @Test("Nobody asks in private chats, or where they or the readers can't write")
    func offer() {
        #expect(offers(.init(name: "")))
        #expect(offers(.init(name: "", isEncrypted: false)))
        #expect(!offers(.init(name: "", isDirect: true, members: [.mockMe, .mockAlice])))
        #expect(!offers(.init(name: "", powerLevelsConfiguration: .init(canUserSendMessage: false))))
        #expect(!offers(.init(name: "", powerLevelsConfiguration: .init(canOrdinaryMemberSendMessage: false))))
        #expect(!offers(.init(name: "", isEncrypted: false, powerLevelsConfiguration: .init(writesOnlyInThreads: true))))
    }
    
    @Test("The author's list has everyone who is in the conversation now, by name, without the author and our bot")
    func readers() throws {
        let left = RoomMemberProxyMock(with: .init(userID: "@left:example.com", membership: .leave))
        let invited = RoomMemberProxyMock(with: .init(userID: "@invited:example.com", membership: .invite))
        let bot = RoomMemberProxyMock(with: .init(userID: SENSConfiguration.rolesWriter, membership: .join))
        let viewModel = makeViewModel(members: [.mockMe, .mockCharlie, left, .mockAlice, invited, bot, .mockBob])
        
        let state = viewModel.context.viewState
        let readers = try state.sortedByName(#require(state.readers(confirmations: [RoomMemberProxyMock.mockBob.userID, left.userID])))
        #expect(readers.confirmed == [RoomMemberProxyMock.mockBob.userID])
        #expect(readers.missing == [RoomMemberProxyMock.mockAlice.userID, RoomMemberProxyMock.mockCharlie.userID])
    }
    
    @Test("There are no numbers while it isn't clear who is in the conversation")
    func membersNotLoaded() {
        #expect(makeViewModel(members: []).context.viewState.readers(confirmations: []) == nil)
    }
    
    @Test("Around an older message the poll lacks answers, until everything after it is loaded")
    func partOfConversation() {
        var state = makeViewModel(members: [.mockMe]).context.viewState
        #expect(state.hasNewestMessages)
        state.timelineState.isLive = false
        state.timelineState.paginationState = .init(backward: .idle, forward: .idle)
        #expect(!state.hasNewestMessages)
        state.timelineState.paginationState = .init(backward: .idle, forward: .endReached)
        #expect(state.hasNewestMessages)
    }
    
    @Test("In a branch's own room everyone is from the same branch, so nobody asks our server")
    func branches() async {
        ConfirmationsServer.reset()
        defer { ConfirmationsServer.reset() }
        ConfirmationsServer.answers = [(200, #"{"branches": {"Filiala Cluj": ["@ana:example.com"]}}"#)]
        let client = ClientProxyMock(.init(readConfirmations: ReadConfirmations(client: ClientSDKMock(.init()), urlSession: ConfirmationsServer.urlSession)))
        let spaceService = SpaceServiceProxyMock(.init())
        spaceService.spaceFilterPublisher = CurrentValueSubject([makeSpace("SENS General", roomID: "!national:example.com"),
                                                                 makeSpace("Filiala Cluj", roomID: "!cluj:example.com")]).asCurrentValuePublisher()
        client.spaceService = spaceService
        
        #expect(await client.branches(roomID: "!cluj:example.com").isEmpty)
        #expect(ConfirmationsServer.requests.isEmpty)
        #expect(await client.branches(roomID: "!national:example.com") == ["Filiala Cluj": ["@ana:example.com"]])
    }
    
    @Test("Asking for an older message says who can see the answers first")
    func ask() {
        let viewModel = makeViewModel(members: [.mockMe, .mockAlice, .mockBob])
        #expect(viewModel.context.viewState.confirmations.isOffered)
        #expect(viewModel.context.alertInfo == nil)
        
        let announcement = ReadConfirmation.Announcement(eventID: "$message", text: "Salut")
        viewModel.context.send(viewAction: .handleTimelineItemMenuAction(itemID: makeMessage().id, action: .askForConfirmation(announcement)))
        #expect(viewModel.context.alertInfo?.id == .askForConfirmation(announcement))
        #expect(viewModel.context.alertInfo?.message?.isEmpty == false)
    }
    
    // MARK: - Helpers
    
    private func makeTimelineItem(for poll: EventTimelineItemProxy) throws -> PollRoomTimelineItem {
        let factory = RoomTimelineItemFactory(userID: ownUserID,
                                              attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock),
                                              stateEventStringBuilder: RoomStateEventStringBuilder(userID: ownUserID))
        return try #require(factory.buildTimelineItem(for: poll, isDM: false) as? PollRoomTimelineItem)
    }
    
    private func makeListText(for poll: EventTimelineItemProxy) throws -> String {
        let attributedStringBuilder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        let builder = RoomEventStringBuilder(stateEventStringBuilder: RoomStateEventStringBuilder(userID: ownUserID),
                                             messageEventStringBuilder: RoomMessageEventStringBuilder(attributedStringBuilder: attributedStringBuilder,
                                                                                                      style: .senderPrefixed),
                                             shouldPrefixSenderName: true)
        return try String(#require(builder.buildAttributedString(for: poll)).characters)
    }
    
    private func makePoll(question: String, isEdited: Bool = false) -> EventTimelineItemProxy {
        let kind = MsgLikeKind.poll(question: question,
                                    kind: .disclosed,
                                    maxSelections: 1,
                                    answers: ReadConfirmation.answers.map { PollAnswer(id: $0.id, text: $0.text) },
                                    votes: [:],
                                    endTime: nil,
                                    hasBeenEdited: isEdited)
        return .init(item: EventTimelineItem(configuration: .init(eventID: "$poll",
                                                                  sender: ownUserID,
                                                                  isOwn: true,
                                                                  isEditable: true,
                                                                  content: .msgLike(content: .init(kind: kind, inReplyTo: nil, threadRoot: nil, threadSummary: nil)))),
                     uniqueID: .init("0"))
    }
    
    private func makeMessage(isOutgoing: Bool = true, isThreaded: Bool = false) -> TextRoomTimelineItem {
        TextRoomTimelineItem(id: .event(uniqueID: .init("message"), eventOrTransactionID: .eventID("$message")),
                             timestamp: .mock,
                             isOutgoing: isOutgoing,
                             isEditable: isOutgoing,
                             canBeRepliedTo: true,
                             sender: .init(id: isOutgoing ? ownUserID : "@ana:example.com"),
                             content: .init(body: "Salut"),
                             properties: .init(isThreaded: isThreaded))
    }
    
    private func makePicture(caption: String?) -> ImageRoomTimelineItem {
        ImageRoomTimelineItem(id: .event(uniqueID: .init("picture"), eventOrTransactionID: .eventID("$picture")),
                              timestamp: .mock,
                              isOutgoing: true,
                              isEditable: true,
                              canBeRepliedTo: true,
                              sender: .init(id: ownUserID),
                              content: .init(filename: "IMG_1.jpeg", caption: caption, source: .mockImage, imageInfo: .mockImage(), contentType: .jpeg))
    }
    
    private func makeSpace(_ name: String, roomID: String) -> SpaceServiceFilter {
        SpaceServiceFilter(room: .mock(id: name, name: name, isSpace: true), level: 0, descendants: [roomID])
    }
    
    private func makeActions(for item: EventBasedTimelineItemProtocol, timelineKind: TimelineKind = .live, isOffered: Bool = true) -> TimelineItemMenuActions? {
        TimelineItemMenuActionProvider(timelineItem: item,
                                       canCurrentUserSendMessage: true,
                                       canCurrentUserRedactSelf: true,
                                       canCurrentUserRedactOthers: false,
                                       canCurrentUserPin: true,
                                       pinnedEventIDs: [],
                                       isViewSourceEnabled: false,
                                       areThreadsEnabled: true,
                                       timelineKind: timelineKind,
                                       emojiProvider: EmojiProvider(userSettings: .mock()),
                                       offersReadConfirmation: isOffered)
            .makeActions()
    }
    
    private func offers(_ configuration: JoinedRoomProxyMockConfiguration) -> Bool {
        JoinedRoomProxyMock(configuration).infoPublisher.value.offersReadConfirmation
    }
    
    private func makeViewModel(members: [RoomMemberProxyMock]) -> TimelineViewModel {
        TimelineViewModel(roomProxy: JoinedRoomProxyMock(.init(name: "", members: members)),
                          timelineController: TimelineControllerMock(.init(timelineItems: [makeMessage()])),
                          userSession: UserSessionMock(.init()),
                          mediaPlayerProvider: MediaPlayerProviderMock(),
                          userIndicatorController: UserIndicatorControllerMock(),
                          appMediator: AppMediatorMock(.init()),
                          analyticsService: AnalyticsServiceMock(.init()),
                          emojiProvider: EmojiProvider(userSettings: .mock()),
                          linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                          timelineControllerFactory: TimelineControllerFactoryMock(.init()))
    }
}

private extension TimelineItemMenuAction {
    var isEndPoll: Bool {
        if case .endPoll = self { true } else { false }
    }
    
    var isAskForConfirmation: Bool {
        if case .askForConfirmation = self { true } else { false }
    }
}
