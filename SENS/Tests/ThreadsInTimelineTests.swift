//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
@testable import ElementX
import Foundation
import MatrixRustSDKMocks
import SwiftUI
import Testing
import UserNotifications

/// What members see of threads in the list of conversations, in a conversation and in a thread.
final class ThreadsInTimelineTests {
    private let room = "1"
    private let threads: MemberThreads
    
    init() {
        ThreadsServer.reset()
        threads = MemberThreads(client: ClientSDKMock(.init()), urlSession: ThreadsServer.urlSession, unread: ["1": ["$root": .init(notifications: 2, mentions: 1)]])
    }
    
    isolated deinit {
        ThreadsServer.reset()
    }
    
    // MARK: - List of conversations
    
    @Test("Unread replies count for their conversation and for the app's icon until the member has read the thread or been in the conversation",
          arguments: [true, false])
    func roomList(isThreadRead: Bool) async throws {
        let clientProxy = ClientProxyMock(.init(roomSummaryProvider: RoomSummaryProviderMock(.init(state: .loaded(.mockRooms))),
                                                totalUnreadNotifications: 5,
                                                threads: threads))
        let viewModel = makeHomeScreenViewModel(clientProxy: clientProxy)
        
        let badges = try #require(viewModel.context.viewState.rooms.first { $0.id == room }?.badges)
        #expect(badges.isDotShown)
        #expect(badges.isMentionShown)
        #expect(badges.notificationCount == 2)
        #expect(clientProxy.unreadCount == 7)
        
        let deferred = deferFulfillment(viewModel.context.$viewState) { [room] in $0.rooms.first { $0.id == room }?.badges.isDotShown == false }
        if isThreadRead {
            threads.didRead(threadRootEventID: "$root", roomID: room, until: .now, isPrivate: false)
        } else {
            threads.didOpen(roomID: room)
        }
        try await deferred.fulfill()
        #expect(clientProxy.unreadCount == 5)
        #expect(threads.unreadPublisher.value.isEmpty == isThreadRead)
    }
    
    @Test("The filters \"Unread\" and \"Mentions\" list a conversation for its new replies until the member has read them or been in the conversation",
          arguments: [RoomListFilter.unreads, .mentions], [true, false])
    func filters(filter: RoomListFilter, isThreadRead: Bool) async throws {
        let filterSubject = CurrentValueSubject<RoomSummaryProviderFilter?, Never>(nil)
        let roomSummaryProvider = RoomSummaryProviderMock(.init(state: .loaded(.mockRooms)))
        roomSummaryProvider.setFilterClosure = { filterSubject.send($0) }
        let viewModel = makeHomeScreenViewModel(clientProxy: ClientProxyMock(.init(roomSummaryProvider: roomSummaryProvider, threads: threads)))
        
        let filtered = deferFulfillment(filterSubject) { [room] in $0 == .all(filters: [filter], roomsWithReplies: [filter: [room]]) }
        viewModel.context.filtersState.activateFilter(filter)
        try await filtered.fulfill()
        
        if isThreadRead {
            threads.didRead(threadRootEventID: "$root", roomID: room, until: .now, isPrivate: false)
        } else {
            threads.didOpen(roomID: room)
        }
        #expect(filterSubject.value == .all(filters: [filter]))
    }
    
    @Test("A new reply without a mention counts for \"Unread\", not for \"Mentions\"")
    func filtersWithoutMention() {
        let threads = MemberThreads(client: nil, unread: ["1": ["$root": .init(notifications: 2, mentions: 0)], "2": ["$other": .init(notifications: 1, mentions: 1)]])
        #expect(threads.rooms(for: [.unreads, .mentions, .people]) == [.unreads: ["1", "2"], .mentions: ["2"]])
        #expect(threads.rooms(for: [.people]).isEmpty)
    }
    
    @Test("Opening a conversation takes the replies out of its number, and so does leaving it or the app. The button for its threads keeps the mark",
          arguments: [true, false])
    func conversation(isLeavingApp: Bool) {
        #expect(threads.unseenReplies(roomID: room).notifications == 2)
        let userSession = UserSessionMock(.init(clientProxy: ClientProxyMock(.init(threads: threads))))
        let viewModel = RoomScreenViewModel(userSession: userSession,
                                            roomProxy: JoinedRoomProxyMock(.init(id: room, name: "")),
                                            initialSelectedPinnedEventID: nil,
                                            analyticsService: AnalyticsServiceMock(.init()),
                                            userIndicatorController: UserIndicatorControllerMock())
        #expect(threads.unseenReplies(roomID: room) == .init())
        #expect(viewModel.state.hasUnreadThreads)
        
        threads.add(.init(eventID: "$new", threadRootEventID: "$root", roomID: room, date: .now + 60, isMention: false))
        #expect(threads.unseenReplies(roomID: room).notifications == 1)
        if isLeavingApp {
            NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil)
        } else {
            viewModel.stop()
        }
        #expect(threads.unseenReplies(roomID: room) == .init())
        #expect(viewModel.state.hasUnreadThreads)
    }
    
    @Test("The notification of a reply goes only once the server has said that its thread is read")
    func replyNotification() async throws {
        let summary = RoomSummary(room: RoomSDKMock(), id: room, settingsMode: .allMessages,
                                  hasUnreadMessages: false, hasUnreadMentions: false, hasUnreadNotifications: false)
        let clientProxy = ClientProxyMock(.init(threads: threads))
        clientProxy.staticRoomSummaryProvider = RoomSummaryProviderMock(.init(state: .loaded([summary])))
        let service = NotificationService(clientProxy: clientProxy, userSettings: .mock())
        let unread = try makeNotification(threadRootEventID: "$root", date: #require(summary.lastMessageDate))
        let read = try makeNotification(threadRootEventID: "$read", date: #require(summary.lastMessageDate))
        
        var isRemoved: ((UNNotification) -> Bool)?
        let cancellable = service.actionsPublisher.sink { action in
            if case .removeDeliveredNotifications(let rule) = action { isRemoved = rule }
        }
        
        service.removeDeliveredNotificationsForFullyReadRooms([summary])
        #expect(isRemoved?(unread) == false)
        #expect(isRemoved?(read) == false)
        
        // The service asks again by itself after the answer, also when it changes no mark.
        isRemoved = nil
        ThreadsServer.setUnread([room: ["$root": (2, 1)]])
        await threads.refresh()
        #expect(isRemoved?(unread) == false)
        #expect(isRemoved?(read) == true)
        
        withExtendedLifetime((service, cancellable)) { }
    }
    
    // MARK: - Under a message
    
    @Test("The line under a message shows the server's number of replies, and asks for it once until something changes")
    func numberOfReplies() async throws {
        let item = makeItem("$root")
        let summary = makeSummary(numberOfReplies: 1)
        ThreadsServer.setThread("$root", in: room, count: 41, content: ["body": "Salut"])
        let viewModel = makeViewModel(timelineController: TimelineControllerMock(.init(timelineItems: [item])))
        #expect(viewModel.state.threadSummary(summary, for: item.id) == summary)
        
        let deferred = deferFulfillment(viewModel.context.$viewState) { !$0.threadsOnServer.isEmpty }
        viewModel.context.send(viewAction: .threadSummaryChanged(itemID: item.id, summary))
        viewModel.context.send(viewAction: .threadSummaryChanged(itemID: item.id, summary))
        try await deferred.fulfill()
        
        #expect(viewModel.state.threadSummary(summary, for: item.id) == makeSummary(numberOfReplies: 41))
        #expect(ThreadsServer.requests.filter { $0.url.path().hasSuffix("/event/$root") }.count == 1)
        // A reply that the library has already, but the server's answer not yet.
        let newSummary = makeSummary(numberOfReplies: 42)
        #expect(viewModel.state.threadSummary(newSummary, for: item.id) == newSummary)
        
        ThreadsServer.setThread("$root", in: room, count: 43, content: ["body": "Salut"])
        let changed = deferFulfillment(viewModel.context.$viewState) { $0.threadsOnServer["$root"]?.numberOfReplies == 43 }
        viewModel.context.send(viewAction: .threadSummaryChanged(itemID: item.id, newSummary))
        try await changed.fulfill()
    }
    
    @Test("A message shows its thread although the library has forgotten it")
    func forgottenThread() async throws {
        let item = makeItem("$root")
        let secondsSinceStart = Int(item.timestamp.timeIntervalSince(ThreadsServer.start))
        ThreadsServer.setThreads(["$root": secondsSinceStart + 60], in: room, nextPage: nil)
        
        let viewModel = makeViewModel(timelineController: TimelineControllerMock(.init(timelineItems: [makeItem("$other"), item])))
        #expect(viewModel.state.threadSummary(nil, for: item.id) == nil)
        try await deferFulfillment(viewModel.context.$viewState) { !$0.threadsOnServer.isEmpty }.fulfill()
        
        #expect(viewModel.state.threadSummary(nil, for: item.id) == makeSummaryFromServer(body: "Salut", numberOfReplies: 5))
        #expect(viewModel.state.threadSummary(nil, for: makeItem("$other").id) == nil)
    }
    
    @Test("A thread that the library knows nothing about shows the newest reply from the server", arguments: [TimelineItemThreadSummary.notLoaded, .loading, .error(message: "")])
    func missingSummary(summary: TimelineItemThreadSummary) async throws {
        let item = makeItem("$root")
        ThreadsServer.setThread("$root", in: room, count: 41, content: ["body": "Salut"])
        let viewModel = makeViewModel(timelineController: TimelineControllerMock(.init(timelineItems: [item])))
        
        let deferred = deferFulfillment(viewModel.context.$viewState) { !$0.threadsOnServer.isEmpty }
        viewModel.context.send(viewAction: .threadSummaryChanged(itemID: item.id, summary))
        try await deferred.fulfill()
        
        #expect(viewModel.state.threadSummary(summary, for: item.id) == makeSummaryFromServer(body: "Salut"))
    }
    
    @Test("Text that the server could read doesn't show in an encrypted room")
    func missingSummaryInEncryptedRoom() async throws {
        let item = makeItem("$root")
        ThreadsServer.setThread("$root", in: room, count: 41, content: ["body": "Salut"])
        let viewModel = makeViewModel(roomProxy: JoinedRoomProxyMock(.init(id: room, name: "", isEncrypted: true)),
                                      timelineController: TimelineControllerMock(.init(timelineItems: [item])))
        
        let deferred = deferFulfillment(viewModel.context.$viewState) { !$0.threadsOnServer.isEmpty }
        viewModel.context.send(viewAction: .threadSummaryChanged(itemID: item.id, .notLoaded))
        try await deferred.fulfill()
        
        #expect(viewModel.state.threadSummary(.notLoaded, for: item.id) == makeSummaryFromServer(body: ""))
    }
    
    // MARK: - In a thread
    
    @Test("The thread loses its marks when its newest reply is on screen, not before")
    func readThread() async throws {
        let items = [makeItem("$root"), makeItem("$first"), makeItem("$last")]
        let roomProxy = JoinedRoomProxyMock(.init(id: room, name: ""))
        let timelineController = TimelineControllerMock(.init(timelineKind: .thread(rootEventID: "$root"), timelineItems: items))
        let viewModel = makeViewModel(roomProxy: roomProxy, timelineController: timelineController)
        
        let notRead = deferFailure(threads.unreadPublisher, timeout: .milliseconds(300)) { $0.isEmpty }
        viewModel.context.send(viewAction: .sendReadReceiptIfNeeded(items[1].id))
        try await notRead.fulfill()
        
        let read = deferFulfillment(threads.unreadPublisher) { $0.isEmpty }
        viewModel.context.send(viewAction: .sendReadReceiptIfNeeded(items[2].id))
        try await read.fulfill()
    }
    
    @Test("Marking the conversation as read takes the marks off its threads")
    func markConversationAsRead() async throws {
        ThreadsServer.setThread("$root", in: room, count: 2, content: ["body": "Salut"])
        for receiptType in ["m.read", "m.read.private"] {
            ThreadsServer.answers["/_matrix/client/v3/rooms/\(room)/receipt/\(receiptType)/$latest"] = [String: String]()
        }
        let viewModel = makeViewModel(timelineController: TimelineControllerMock(.init(timelineItems: [makeItem("$root")])))
        #expect(viewModel.state.unreadThreadRootEventIDs == ["$root"])
        
        let deferred = deferFulfillment(viewModel.context.$viewState) { $0.unreadThreadRootEventIDs.isEmpty }
        viewModel.context.send(viewAction: .markAllAsRead)
        try await deferred.fulfill()
    }
    
    @Test("The button to the first message shows only in a thread, while that message isn't on screen")
    func threadStartButton() {
        let thread = makeViewModel(timelineController: TimelineControllerMock(.init(timelineKind: .thread(rootEventID: "$root"), timelineItems: [makeItem("$last")])))
        #expect(!thread.state.shouldShowJumpToThreadStart)
        thread.state.bindings.isThreadStartVisible = false
        #expect(thread.state.shouldShowJumpToThreadStart)
        
        let conversation = makeViewModel(timelineController: TimelineControllerMock(.init(timelineItems: [makeItem("$last")])))
        conversation.state.bindings.isThreadStartVisible = false
        #expect(!conversation.state.shouldShowJumpToThreadStart)
    }
    
    @Test("Going to the first message loads older replies until it's there")
    func jumpToThreadStart() async throws {
        var pages = [[makeItem("$third")], [makeItem("$root"), makeItem("$first"), makeItem("$second")]]
        let timelineController = TimelineControllerMock(.init(timelineKind: .thread(rootEventID: "$root"),
                                                              timelineItems: [makeItem("$last")],
                                                              paginationState: .init(backward: .idle, forward: .endReached)))
        timelineController.paginateBackwardsRequestSizeClosure = { [weak timelineController] _ in
            guard let timelineController else { return .failure(.generic) }
            timelineController.timelineItems = pages.removeFirst() + timelineController.timelineItems
            timelineController.callbacks.send(.updatedTimelineItems(timelineItems: timelineController.timelineItems, isSwitchingTimelines: false))
            return .success(())
        }
        let viewModel = makeViewModel(timelineController: timelineController)
        #expect(viewModel.state.timelineState.focussedEvent == nil)
        
        let deferred = deferFulfillment(viewModel.context.$viewState) { $0.timelineState.focussedEvent == .init(eventID: "$root", appearance: .immediate) }
        viewModel.context.send(viewAction: .scrollToThreadStart)
        try await deferred.fulfill()
        #expect(timelineController.paginateBackwardsRequestSizeCallsCount == 2)
        
        // It's there now, so nothing has to load.
        let animated = deferFulfillment(viewModel.context.$viewState) { $0.timelineState.focussedEvent?.appearance == .animated }
        viewModel.context.send(viewAction: .scrollToThreadStart)
        try await animated.fulfill()
        #expect(timelineController.paginateBackwardsRequestSizeCallsCount == 2)
    }
    
    @Test("Going to the first message says so when older replies don't load")
    func jumpToThreadStartFailure() async {
        let timelineController = TimelineControllerMock(.init(timelineKind: .thread(rootEventID: "$root"),
                                                              timelineItems: [makeItem("$last")],
                                                              paginationState: .init(backward: .idle, forward: .endReached)))
        timelineController.paginateBackwardsRequestSizeReturnValue = .failure(.generic)
        let userIndicatorController = UserIndicatorControllerMock()
        let viewModel = makeViewModel(timelineController: timelineController, userIndicatorController: userIndicatorController)
        
        await waitForConfirmation("The member is told", timeout: .seconds(5)) { confirm in
            userIndicatorController.submitIndicatorDelayClosure = { indicator, _ in
                if indicator.title == L10n.errorFailedLoadingMessages { confirm() }
            }
            viewModel.context.send(viewAction: .scrollToThreadStart)
        }
        #expect(viewModel.state.timelineState.focussedEvent == nil)
    }
    
    // MARK: - Helpers
    
    private func makeItem(_ eventID: String) -> TextRoomTimelineItem {
        TextRoomTimelineItem(id: .event(uniqueID: .init(eventID), eventOrTransactionID: .eventID(eventID)),
                             timestamp: .mock,
                             isOutgoing: false,
                             isEditable: false,
                             canBeRepliedTo: true,
                             sender: .init(id: "@ion:example.com"),
                             content: .init(body: "Bună"))
    }
    
    private func makeSummary(numberOfReplies: Int) -> TimelineItemThreadSummary {
        .loaded(senderID: "@ion:example.com",
                sender: .init(id: "@ion:example.com", displayName: "Ion"),
                latestEventContent: .message(.text(.init(body: "Bună"))),
                numberOfReplies: numberOfReplies)
    }
    
    private func makeSummaryFromServer(body: String, numberOfReplies: Int = 41) -> TimelineItemThreadSummary {
        .loaded(senderID: "@ana:example.com",
                sender: .init(id: "@ana:example.com", displayName: "@ana:example.com"),
                latestEventContent: .message(.text(.init(body: body))),
                numberOfReplies: numberOfReplies)
    }
    
    private func makeNotification(threadRootEventID: String, date: Date) throws -> UNNotification {
        try UNNotification.with(userInfo: [NotificationConstants.UserInfoKey.roomIdentifier: room,
                                           NotificationConstants.UserInfoKey.threadRootEventIdentifier: threadRootEventID,
                                           NotificationConstants.UserInfoKey.eventDate: date])
    }
    
    private func makeHomeScreenViewModel(clientProxy: ClientProxyMock) -> HomeScreenViewModel {
        let userSession = UserSessionMock(.init(clientProxy: clientProxy))
        return HomeScreenViewModel(userSession: userSession,
                                   availableSessionsPublisher: .init([.init(userSession: userSession)]),
                                   selectedRoomPublisher: CurrentValueSubject<String?, Never>(nil).asCurrentValuePublisher(),
                                   analyticsService: AnalyticsServiceMock(.init()),
                                   bugReportService: BugReportServiceMock(.init()),
                                   userIndicatorController: UserIndicatorControllerMock())
    }
    
    private func makeViewModel(roomProxy: JoinedRoomProxyMock? = nil,
                               timelineController: TimelineControllerMock,
                               userIndicatorController: UserIndicatorControllerMock = .init()) -> TimelineViewModel {
        let userSession = UserSessionMock(.init(clientProxy: ClientProxyMock(.init(threads: threads))))
        return TimelineViewModel(roomProxy: roomProxy ?? JoinedRoomProxyMock(.init(id: room, name: "", isEncrypted: false)),
                                 timelineController: timelineController,
                                 userSession: userSession,
                                 mediaPlayerProvider: MediaPlayerProviderMock(),
                                 userIndicatorController: userIndicatorController,
                                 appMediator: AppMediatorMock(.init()),
                                 analyticsService: AnalyticsServiceMock(.init()),
                                 emojiProvider: EmojiProvider(userSettings: .mock()),
                                 linkMetadataProvider: LinkMetadataProvider(userSession: userSession),
                                 timelineControllerFactory: TimelineControllerFactoryMock(.init()))
    }
}
