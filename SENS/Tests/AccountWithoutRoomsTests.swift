//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
@testable import ElementX
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing

/// Runs Element's own `ClientProxy` with a stand-in for its library.
struct AccountWithoutRoomsTests {
    private enum MockError: Error { case noRoomInfo, noSession }
    
    private var roomList: RoomListSDKMock!
    private var clientProxy: ClientProxy!
    
    /// The list in which the app looks up a room from a link.
    private var allRooms: StaticRoomSummaryProviderProtocol { clientProxy.staticRoomSummaryProvider }
    
    @Test("An account without rooms opens a link to a room, and shows its first room when that comes later")
    mutating func noRooms() async throws {
        try await setupClientProxy(loadingState: .notLoaded)
        #expect(!allRooms.statePublisher.value.isLoaded)
        
        let loaded = deferFulfillment(allRooms.statePublisher) { $0.isLoaded }
        serverAnswers(numberOfRooms: 0)
        try await loaded.fulfill()
        
        // Without an answer here, "Loading" would never go.
        let room = await clientProxy.roomForIdentifier("!room:example.com")
        #expect(room == nil)
        
        let firstRoom = deferFulfillment(allRooms.roomListPublisher) { $0.map(\.id) == ["!first:example.com"] }
        try addRoom(id: "!first:example.com", toListWithPageSize: .max)
        try await firstRoom.fulfill()
    }
    
    @Test("The app also starts when the phone already knows that the account has no rooms")
    mutating func noRoomsSinceLastTime() async throws {
        try await setupClientProxy(loadingState: .loaded(maximumNumberOfRooms: 0))
        
        try await deferFulfillment(allRooms.statePublisher) { $0.isLoaded }.fulfill()
    }
    
    @Test("In an account with rooms, the other lists still wait until the first rooms show")
    mutating func rooms() async throws {
        try await setupClientProxy(loadingState: .notLoaded)
        
        let loadedTooEarly = deferFailure(allRooms.statePublisher, timeout: .milliseconds(500)) { $0.isLoaded }
        serverAnswers(numberOfRooms: 1)
        try await loadedTooEarly.fulfill()
        
        let loaded = deferFulfillment(allRooms.statePublisher) { $0.isLoaded }
        try addRoom(id: "!first:example.com", toListWithPageSize: 100)
        try await loaded.fulfill()
    }
    
    @Test("The wait ends in an account with only a space, which the server counts and the list leaves out")
    func onlySpace() async {
        let list = RoomSummaryProviderMock(.init(state: .loaded([])))
        list.statePublisher = CurrentValueSubject<RoomSummaryProviderState, Never>(.loaded(totalNumberOfRooms: 1)).asCurrentValuePublisher()
        
        await waitForConfirmation("The wait ends", timeout: .seconds(5)) { confirm in
            Task {
                await list.waitForRooms(patience: .milliseconds(10))
                confirm()
            }
        }
    }
    
    // MARK: - Helpers
    
    private mutating func setupClientProxy(loadingState: RoomListLoadingState) async throws {
        roomList = RoomListSDKMock(.init(loadingState: loadingState))
        
        let client = ClientSDKMock(.init(userID: "@ana:example.com"))
        client.sessionThrowableError = MockError.noSession // Or the app asks a real server for unread replies in threads.
        let roomListService = RoomListServiceSDKMock(.init(roomList: roomList))
        client.syncServiceReturnValue = SyncServiceBuilderSDKMock(.init(syncService: SyncServiceSDKMock(.init(roomListService: roomListService))))
        clientProxy = try await ClientProxy(client: client,
                                            networkMonitor: NetworkMonitorMock(.init()),
                                            userSettings: .mock(),
                                            analyticsService: AnalyticsServiceMock(.init()))
    }
    
    private func serverAnswers(numberOfRooms: UInt32) {
        let state = RoomListLoadingState.loaded(maximumNumberOfRooms: numberOfRooms)
        roomList.loadingStateListenerReturnValue = .init(state: state, stateStream: TaskHandleSDKMock())
        for listener in roomList.loadingStateListenerReceivedInvocations {
            listener.onUpdate(state: state)
        }
    }
    
    /// - Parameters:
    ///   - id: The room's ID.
    ///   - pageSize: Tells the lists apart: only the one for links loads all rooms at once.
    private func addRoom(id: String, toListWithPageSize pageSize: UInt32) throws {
        let list = try #require(roomList.entriesWithDynamicAdaptersPageSizeListenerReceivedInvocations.first { $0.pageSize == pageSize })
        let room = RoomSDKMock()
        room.idReturnValue = id
        room.latestEventReturnValue = LatestEventValue.none
        room.roomInfoThrowableError = MockError.noRoomInfo
        list.listener.onUpdate(roomEntriesUpdate: [.append(values: [room])])
    }
}
