//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

/// Conversations where most members write only in threads.
struct OnlyInThreadsTests {
    private let item = TextRoomTimelineItem(id: .event(uniqueID: .init("$mine"), eventOrTransactionID: .eventID("$mine")),
                                            timestamp: .mock,
                                            isOutgoing: true,
                                            isEditable: true,
                                            canBeRepliedTo: true,
                                            sender: .init(id: "@ana:example.com"),
                                            content: .init(body: "Salut"))
    
    @Test("A member has to write in threads where messages are allowed and everything else isn't, but not where the server can't read them")
    func powerLevels() {
        #expect(makeRoomInfo(.init(writesOnlyInThreads: true)).ownUserWritesOnlyInThreads)
        #expect(!makeRoomInfo(.init()).ownUserWritesOnlyInThreads)
        #expect(!makeRoomInfo(.init(canUserSendMessage: false)).ownUserWritesOnlyInThreads)
        #expect(!makeRoomInfo(.init(writesOnlyInThreads: true), isEncrypted: true).ownUserWritesOnlyInThreads)
    }
    
    @Test("A reply typed into a notification stays in its thread, and starts one only where the member can't write otherwise")
    func replyFromNotification() {
        let room = makeRoomInfo(.init(writesOnlyInThreads: true))
        #expect(room.threadRootEventID(forReplyTo: "$new", in: nil) == "$new")
        #expect(room.threadRootEventID(forReplyTo: "$new", in: "$root") == "$root")
        
        let otherRoom = makeRoomInfo(.init())
        #expect(otherRoom.threadRootEventID(forReplyTo: "$new", in: nil) == nil)
        #expect(otherRoom.threadRootEventID(forReplyTo: "$new", in: "$root") == "$root")
    }
    
    @Test("In the conversation, a message can only be answered in a thread, from its menu and by swiping")
    func conversation() throws {
        let state = makeViewModel(writesOnlyInThreads: true).state
        #expect(state.needsThreadToWrite)
        #expect(state.replyAction(for: item) == .replyInThread)
        
        let actions = try #require(makeActions(state: state)?.actions)
        #expect(actions.contains(.replyInThread))
        #expect(!actions.contains(.reply(isThread: false)))
        #expect(!actions.contains(.edit))
        #expect(actions.contains(.copy))
    }
    
    @Test("In a thread, everything is as in other conversations")
    func thread() throws {
        let state = makeViewModel(timelineKind: .thread(rootEventID: "$root"), writesOnlyInThreads: true).state
        #expect(!state.needsThreadToWrite)
        #expect(state.replyAction(for: item) == .reply(isThread: false))
        
        let actions = try #require(makeActions(state: state)?.actions)
        #expect(actions.contains(.reply(isThread: false)))
        #expect(actions.contains(.edit))
    }
    
    @Test("Whoever may write in the conversation keeps all actions")
    func otherConversation() throws {
        let state = makeViewModel(writesOnlyInThreads: false).state
        #expect(!state.needsThreadToWrite)
        #expect(state.replyAction(for: item) == .reply(isThread: false))
        
        let actions = try #require(makeActions(state: state)?.actions)
        #expect(actions.contains(.reply(isThread: false)))
        #expect(actions.contains(.replyInThread))
        #expect(actions.contains(.edit))
    }
    
    // MARK: - Helpers
    
    private func makeRoomInfo(_ powerLevels: RoomPowerLevelsProxyMock.Configuration, isEncrypted: Bool = false) -> RoomInfoProxyProtocol {
        JoinedRoomProxyMock(.init(name: "", isEncrypted: isEncrypted, powerLevelsConfiguration: powerLevels)).infoPublisher.value
    }
    
    private func makeViewModel(timelineKind: TimelineKind = .live, writesOnlyInThreads: Bool) -> TimelineViewModel {
        TimelineViewModel(roomProxy: JoinedRoomProxyMock(.init(name: "", isEncrypted: false, powerLevelsConfiguration: .init(writesOnlyInThreads: writesOnlyInThreads))),
                          timelineController: TimelineControllerMock(.init(timelineKind: timelineKind, timelineItems: [item])),
                          userSession: UserSessionMock(.init()),
                          mediaPlayerProvider: MediaPlayerProviderMock(),
                          userIndicatorController: UserIndicatorControllerMock(),
                          appMediator: AppMediatorMock(.init()),
                          analyticsService: AnalyticsServiceMock(.init()),
                          emojiProvider: EmojiProvider(userSettings: .mock()),
                          linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                          timelineControllerFactory: TimelineControllerFactoryMock(.init()))
    }
    
    private func makeActions(state: TimelineViewState) -> TimelineItemMenuActions? {
        TimelineItemMenuActionProvider(timelineItem: item,
                                       canCurrentUserSendMessage: state.canCurrentUserSendMessage,
                                       canCurrentUserRedactSelf: true,
                                       canCurrentUserRedactOthers: false,
                                       canCurrentUserPin: false,
                                       pinnedEventIDs: [],
                                       isViewSourceEnabled: false,
                                       areThreadsEnabled: true,
                                       timelineKind: state.timelineKind,
                                       emojiProvider: state.emojiProvider,
                                       needsThreadToWrite: state.needsThreadToWrite)
            .makeActions()
    }
}
