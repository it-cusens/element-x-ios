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

/// The last message in the conversation list. In a private chat, the title above it is already the name of the other person.
@MainActor
struct PrivateChatLineTests {
    @Test("In a private chat, the other person's message stands without their name", arguments: ThreadListTests.Message.allCases)
    func privateChat(message: ThreadListTests.Message) async throws {
        #expect(try await lastMessage(in: .chat(with: [.maria]), from: .maria, message) == message.words)
    }
    
    @Test("One's own message has \"You\" in front, in a private chat too")
    func ownMessage() async throws {
        #expect(try await lastMessage(in: .chat(with: [.maria]), from: .me) == "\(L10n.commonYou): \(ThreadListTests.Message.text.words)")
    }
    
    @Test("In every other room, the message has its sender's name in front", arguments: [
        .init(isDirect: false, people: [.maria]), // A room that has only two members
        .init(isDirect: false, people: [.maria, .ion]),
        .chat(with: [.maria, .ion]), // A private chat with a third person in it
        .chat(with: [.ion]), // Maria left, and the title is Ion's name
        .init(name: "Proiect", isDirect: true, people: [.maria]) // The title is not Maria's name
    ] as [Chat])
    func otherRooms(chat: Chat) async throws {
        #expect(try await lastMessage(in: chat, from: .maria) == "Maria Pop: \(ThreadListTests.Message.text.words)")
    }
    
    // MARK: - Helpers
    
    nonisolated enum Person: String {
        case me = "Test", maria = "Maria Pop", ion = "Ion Ene"
        
        var id: String { "@\(self).example:example.com" }
    }
    
    /// A room with these people and oneself in it.
    nonisolated struct Chat {
        var name: String?
        let isDirect: Bool
        let people: [Person]
        
        static func chat(with people: [Person]) -> Self { .init(isDirect: true, people: people) }
    }
    
    private func lastMessage(in chat: Chat, from sender: Person, _ message: ThreadListTests.Message = .text) async throws -> String? {
        let provider = try await Self.makeProvider(rooms: [Self.makeRoom("!1:example.com", chat, from: sender, message.content)])
        return provider.roomListPublisher.value.first?.lastMessage?.string
    }
    
    static func makeRoom(_ id: String, _ chat: Chat, from sender: Person, _ content: TimelineItemContent, at date: Date = .now) -> RoomSDKMock {
        let room = RoomSDKMock()
        room.idReturnValue = id
        room.roomInfoReturnValue = RoomInfo(id: id, chat)
        room.latestEventReturnValue = .remote(timestamp: Timestamp(date.timeIntervalSince1970 * 1000),
                                              sender: sender.id,
                                              isOwn: sender == .me,
                                              profile: .ready(displayName: sender.rawValue, displayNameAmbiguous: false, avatarUrl: nil, status: nil, call: nil),
                                              content: content)
        return room
    }
    
    static func makeProvider(rooms: [RoomSDKMock]) async throws -> RoomSummaryProvider {
        let attributedStringBuilder = AttributedStringBuilder(mentionBuilder: PlainMentionBuilder(), permalinkBuilder: .mock)
        let provider = RoomSummaryProvider(roomListService: RoomListServiceSDKMock(),
                                           eventStringBuilder: RoomEventStringBuilder(stateEventStringBuilder: RoomStateEventStringBuilder(userID: Person.me.id),
                                                                                      messageEventStringBuilder: .init(attributedStringBuilder: attributedStringBuilder, style: .senderPrefixed),
                                                                                      shouldPrefixSenderName: true),
                                           name: "Test",
                                           notificationSettings: NotificationSettingsProxyMock(with: .init()),
                                           userSettings: .mock())
        let controller = RoomListDynamicEntriesControllerSDKMock()
        controller.setFilterKindReturnValue = true
        let entries = RoomListEntriesWithDynamicAdaptersResultSDKMock()
        entries.controllerReturnValue = controller
        let roomList = RoomListSDKMock()
        roomList.entriesWithDynamicAdaptersPageSizeListenerReturnValue = entries
        roomList.loadingStateListenerReturnValue = .init(state: .loaded(maximumNumberOfRooms: UInt32(rooms.count)), stateStream: TaskHandleSDKMock())
        provider.setRoomList(roomList)
        
        let listener = try #require(roomList.entriesWithDynamicAdaptersPageSizeListenerReceivedArguments?.listener)
        let deferred = deferFulfillment(provider.roomListPublisher) { $0.count == rooms.count }
        listener.onUpdate(roomEntriesUpdate: [.append(values: rooms)])
        try await deferred.fulfill()
        return provider
    }
}

private extension RoomInfo {
    init(id: String, _ chat: PrivateChatLineTests.Chat) {
        let title = chat.name ?? chat.people.map(\.rawValue).joined(separator: ", ")
        let count = UInt64(chat.people.count + 1)
        self.init(id: id, encryptionState: .encrypted, creators: nil, displayName: title, rawName: chat.name, topic: nil, avatarUrl: nil,
                  isDirect: chat.isDirect, isDm: chat.isDirect && count <= 2, isPublic: false, isSpace: false, successorRoom: nil,
                  isFavourite: false, isLowPriority: false, canonicalAlias: nil, alternativeAliases: [], membership: .joined, inviter: nil,
                  heroes: chat.people.map { RoomHero(userId: $0.id, displayName: $0.rawValue, avatarUrl: nil, status: nil, call: nil) },
                  activeMembersCount: count, invitedMembersCount: 0, joinedMembersCount: count, activeServiceMembersCount: 0, serviceMembers: [],
                  highlightCount: 0, notificationCount: 0, cachedUserDefinedNotificationMode: nil, hasRoomCall: false, activeRoomCallParticipants: [],
                  activeRoomCallConsensusIntent: .none, isMarkedUnread: false, numUnreadMessages: 0, numUnreadNotifications: 0, numUnreadMentions: 0,
                  pinnedEventIds: [], joinRule: nil, historyVisibility: .shared, powerLevels: nil, roomVersion: nil, privilegedCreatorsRole: false)
    }
}
