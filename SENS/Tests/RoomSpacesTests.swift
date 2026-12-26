//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
import Dynamic
@testable import ElementX
import Testing
import UserNotifications

struct RoomSpacesTests {
    private var viewModel: HomeScreenViewModelProtocol!
    
    @Test("A room in several spaces belongs to the smallest one, whatever their order")
    func severalSpaces() {
        let general = makeSpace("SENS General", members: 900, rooms: ["national", "shared"])
        let branch = makeSpace("Filiala Cluj", members: 40, rooms: ["local", "shared"])
        let names = ["national": "SENS General", "shared": "Filiala Cluj", "local": "Filiala Cluj"]
        
        #expect([general, branch].spaceNames == names)
        #expect([branch, general].spaceNames == names)
    }
    
    @Test("A branch inside SENS General gives its name to its rooms, but not to itself")
    func nestedSpaces() {
        let general = makeSpace("SENS General", members: 900, rooms: ["national", "Filiala Cluj"])
        // The SDK lists a space inside another one among its own rooms.
        let branch = makeSpace("Filiala Cluj", members: 40, level: 1, rooms: ["Filiala Cluj", "local"])
        
        #expect([general, branch].spaceNames == ["national": "SENS General", "Filiala Cluj": "SENS General", "local": "Filiala Cluj"])
    }
    
    @Test("VoiceOver reads the space right after the room's name")
    func voiceOver() {
        var room = HomeScreenRoom.placeholder()
        #expect(room.nameWithSpace == room.name)
        
        room.spaceName = "Filiala Cluj"
        #expect(room.nameWithSpace == "\(room.name), Filiala Cluj")
    }
    
    @Test("A space always has the same colour, and SENS General one that no branch has")
    func colours() {
        #expect(Shade.ofSpace("Filiala Cluj").uiColor === Shade.onSky.uiColor)
        #expect(Shade.ofSpace("Filiala Prahova").uiColor === Shade.onPeach.uiColor)
        let general = Shade.ofSpace("SENS General").uiColor
        #expect(Shade.branches.allSatisfy { $0.uiColor !== general })
    }
    
    @Test("The room list shows each room's space, except for private chats, and follows when a space is joined, renamed or left")
    mutating func roomList() async throws {
        let spaces = CurrentValueSubject<[SpaceServiceFilter], Never>([])
        setupViewModel(spaces: spaces.asCurrentValuePublisher())
        let context = viewModel.context
        #expect(context.viewState.rooms.first { $0.id == "1" }?.isDirect == false)
        #expect(context.viewState.rooms.first { $0.id == "5" }?.isDirect == true)
        #expect(context.viewState.rooms.allSatisfy { $0.spaceName == nil })
        
        for (space, name) in [(makeSpace("Filiala Cluj", members: 40, rooms: ["1", "5"]), "Filiala Cluj"),
                              (makeSpace("Filiala Cluj", renamedTo: "Cluj-Napoca", members: 40, rooms: ["1", "5"]), "Cluj-Napoca")] {
            let deferred = deferFulfillment(context.$viewState) { $0.rooms.first { $0.id == "1" }?.spaceName == name }
            spaces.send([space])
            try await deferred.fulfill()
            #expect(context.viewState.rooms.filter { $0.spaceName != nil }.map(\.id) == ["1"])
        }
        
        let deferred = deferFulfillment(context.$viewState) { $0.rooms.allSatisfy { $0.spaceName == nil } }
        spaces.send([])
        try await deferred.fulfill()
    }
    
    // MARK: - Notifications
    
    @Test("A notification names the room with its branch", arguments: [("Anunțuri", "Filiala Cluj", "Anunțuri · Cluj"),
                                                                       ("Anunțuri", "SENS General", "Anunțuri · SENS General"),
                                                                       ("Anunțuri", nil, "Anunțuri"),
                                                                       ("Consiliu Constanța", "Filiala Constanța", "Consiliu Constanța"),
                                                                       ("Dezvoltare", "Filiala Olt", "Dezvoltare · Olt")])
    func notification(room: String, space: String?, line: String) async {
        let content = await makeNotification(for: .init(roomID: "1", senderDisplayName: "Maria", roomDisplayName: room), space: space)
        
        #expect(content.subtitle == line)
        #expect(Dynamic(content, memberName: "communicationContext").displayName == line)
    }
    
    @Test("A notification from a thread names the branch too")
    func threadNotification() async {
        let content = await makeNotification(for: .init(roomID: "1", senderDisplayName: "Maria", roomDisplayName: "Anunțuri", threadRootEventID: "$thread"),
                                             space: "Filiala Cluj")
        
        #expect(Dynamic(content, memberName: "communicationContext").displayName == L10n.notificationThreadInRoom("Anunțuri · Cluj"))
    }
    
    @Test("A private chat has no branch, also when it was added to a space, and neither has an invitation to a space")
    func noBranch() {
        let chat = NotificationItemProxyMock(.init(roomID: "1", roomDisplayName: "Maria", isRoomDirect: true))
        #expect(chat.roomNameWithSpace(["1": "Filiala Cluj"]) == "Maria")
        
        let space = NotificationItemProxyMock(.init(roomID: "1", roomDisplayName: "Filiala Cluj"))
        space.isRoomSpace = true
        #expect(space.roomNameWithSpace(["1": "SENS General"]) == "Filiala Cluj")
    }
    
    @Test("The branches are saved for notifications, stay while the spaces load after a start, and go when the last space is left")
    mutating func savedForNotifications() {
        let saved = ["1": "Filiala Cluj"]
        let settings = UserSettings.mock()
        settings.account.nseSpaceNamesSnapshot = saved
        let spaces = CurrentValueSubject<[SpaceServiceFilter], Never>([])
        setupViewModel(spaces: spaces.asCurrentValuePublisher(), userSettings: settings)
        #expect(settings.account.nseSpaceNamesSnapshot == saved)
        
        spaces.send([makeSpace("Filiala Iași", members: 40, rooms: ["2"])])
        #expect(settings.account.nseSpaceNamesSnapshot == ["2": "Filiala Iași"])
        
        spaces.send([])
        #expect(settings.account.nseSpaceNamesSnapshot.isEmpty)
    }
    
    // MARK: - Helpers
    
    private func makeNotification(for item: NotificationItemProxyMockConfiguration, space: String?) async -> UNMutableNotificationContent {
        let userSession = NSEUserSessionMock(.init())
        userSession.userSettings.account.nseSpaceNamesSnapshot = space.map { [item.roomID: $0] } ?? [:]
        let attributedStringBuilder = AttributedStringBuilder(mentionBuilder: PlainMentionBuilder(), permalinkBuilder: .mock, rendersEmoticonsAsImages: false)
        let builder = NotificationContentBuilder(messageEventStringBuilder: .init(attributedStringBuilder: attributedStringBuilder, style: .plain),
                                                 userSession: userSession,
                                                 isRoomJoinedByOtherAccounts: false)
        let itemProxy = NotificationItemProxyMock(item)
        itemProxy.isRoomSpace = false
        var content = UNMutableNotificationContent()
        await builder.process(notificationContent: &content, notificationItem: itemProxy, mediaProvider: MediaProviderMock(.init()))
        return content
    }
    
    private func makeSpace(_ id: String, renamedTo name: String? = nil, members: Int, level: UInt = 0, rooms: Set<String>) -> SpaceServiceFilter {
        SpaceServiceFilter(room: .mock(id: id, name: name, isSpace: true, joinedMembersCount: members), level: level, descendants: rooms)
    }
    
    private mutating func setupViewModel(spaces: CurrentValuePublisher<[SpaceServiceFilter], Never>, userSettings: UserSettings = .mock()) {
        let clientProxy = ClientProxyMock(.init(roomSummaryProvider: RoomSummaryProviderMock(.init(state: .loaded(.mockRooms)))))
        let spaceService = SpaceServiceProxyMock(.init())
        spaceService.spaceFilterPublisher = spaces
        clientProxy.spaceService = spaceService
        let userSession = UserSessionMock(.init(clientProxy: clientProxy, userSettings: userSettings))
        
        viewModel = HomeScreenViewModel(userSession: userSession,
                                        availableSessionsPublisher: .init([.init(userSession: userSession)]),
                                        selectedRoomPublisher: CurrentValueSubject<String?, Never>(nil).asCurrentValuePublisher(),
                                        analyticsService: AnalyticsServiceMock(.init()),
                                        bugReportService: BugReportServiceMock(.init()),
                                        userIndicatorController: UserIndicatorControllerMock())
    }
}
