//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
@testable import ElementX
import Testing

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
    
    // MARK: - Helpers
    
    private func makeSpace(_ id: String, renamedTo name: String? = nil, members: Int, level: UInt = 0, rooms: Set<String>) -> SpaceServiceFilter {
        SpaceServiceFilter(room: .mock(id: id, name: name, isSpace: true, joinedMembersCount: members), level: level, descendants: rooms)
    }
    
    private mutating func setupViewModel(spaces: CurrentValuePublisher<[SpaceServiceFilter], Never>) {
        let clientProxy = ClientProxyMock(.init(roomSummaryProvider: RoomSummaryProviderMock(.init(state: .loaded(.mockRooms)))))
        let spaceService = SpaceServiceProxyMock(.init())
        spaceService.spaceFilterPublisher = spaces
        clientProxy.spaceService = spaceService
        let userSession = UserSessionMock(.init(clientProxy: clientProxy))
        
        viewModel = HomeScreenViewModel(userSession: userSession,
                                        availableSessionsPublisher: .init([.init(userSession: userSession)]),
                                        selectedRoomPublisher: CurrentValueSubject<String?, Never>(nil).asCurrentValuePublisher(),
                                        analyticsService: AnalyticsServiceMock(.init()),
                                        bugReportService: BugReportServiceMock(.init()),
                                        userIndicatorController: UserIndicatorControllerMock())
    }
}
