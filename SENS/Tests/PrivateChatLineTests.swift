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
        .init(isDirect: true, people: [.maria], unnamedMembers: 1), // The same, before the server has said who the third one is
        .chat(with: [.ion]), // Maria left, and the title is Ion's name
        .init(name: "Proiect", isDirect: true, people: [.maria]), // The title is not Maria's name
        .init(alias: "ion.ene", isDirect: true, people: [.maria]) // Nor here, and it could pass for someone else's
    ] as [Chat])
    func otherRooms(chat: Chat) async throws {
        #expect(try await lastMessage(in: chat, from: .maria) == "Maria Pop: \(ThreadListTests.Message.text.words)")
    }
    
    @Test("A stranger without a name keeps their address, because the title has only a part of it")
    func stranger() async throws {
        let chat = Chat.chat(with: [.stranger])
        #expect(chat.title == "maria.pop")
        #expect(try await lastMessage(in: chat, from: .stranger) == "@maria.pop:example.com: \(ThreadListTests.Message.text.words)")
    }
    
    // MARK: - Helpers
    
    nonisolated enum Person {
        case me, maria, ion, stranger
        
        var id: String { self == .stranger ? "@maria.pop:example.com" : "@\(self).example:example.com" }
        
        var name: String? {
            switch self {
            case .me: "Test"
            case .maria: "Maria Pop"
            case .ion: "Ion Ene"
            case .stranger: nil
            }
        }
    }
    
    /// A room with these people and oneself in it.
    nonisolated struct Chat {
        var name: String?
        var alias: String?
        let isDirect: Bool
        let people: [Person]
        var unnamedMembers: UInt64 = 0
        
        /// As the SDK makes it.
        var title: String { name ?? alias ?? people.map { $0.name ?? "maria.pop" }.joined(separator: ", ") }
        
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
                                              profile: .ready(displayName: sender.name, displayNameAmbiguous: false, avatarUrl: nil, status: nil, call: nil),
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
        let count = UInt64(chat.people.count) + 1 + chat.unnamedMembers
        self.init(id: id, encryptionState: .encrypted, creators: nil, displayName: chat.title, rawName: chat.name, topic: nil, avatarUrl: nil,
                  isDirect: chat.isDirect, isDm: chat.isDirect && count <= 2, isPublic: false, isSpace: false, successorRoom: nil,
                  isFavourite: false, isLowPriority: false, canonicalAlias: chat.alias.map { "#\($0):example.com" }, alternativeAliases: [], membership: .joined, inviter: nil,
                  heroes: chat.people.map { RoomHero(userId: $0.id, displayName: $0.name, avatarUrl: nil, status: nil, call: nil) },
                  activeMembersCount: count, invitedMembersCount: 0, joinedMembersCount: count, activeServiceMembersCount: 0, serviceMembers: [],
                  highlightCount: 0, notificationCount: 0, cachedUserDefinedNotificationMode: nil, hasRoomCall: false, activeRoomCallParticipants: [],
                  activeRoomCallConsensusIntent: .none, isMarkedUnread: false, numUnreadMessages: 0, numUnreadNotifications: 0, numUnreadMentions: 0,
                  pinnedEventIds: [], joinRule: nil, historyVisibility: .shared, powerLevels: nil, roomVersion: nil, privilegedCreatorsRole: false)
    }
}
