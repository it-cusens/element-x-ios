//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
@testable import ElementX
import Foundation
import Testing

/// The branches and offices in the lists where members look for a chat or a person.
final class SearchScreensTests {
    private let clientProxy: ClientProxyMock
    private let userSession: UserSessionMock
    private let rooms: [RoomSummary] = [
        .mock(id: "cluj", name: "Anunțuri", canonicalAlias: "#anunturi-cluj:cusens.eu"),
        .mock(id: "iasi", name: "Anunțuri"),
        .mock(id: "general", name: "General", canonicalAlias: "#general:cusens.eu"),
        .mock(id: "maria", name: "Maria Pop", person: .maria),
        .mock(id: "dan", name: "Dan Pop", person: .dan)
    ]
    private let spaces = CurrentValueSubject<[SpaceServiceFilter], Never>([])
    private let offices = ["@ana.pop:cusens.eu": ["Copreședinte · Cluj"],
                           "@maria.pop:cusens.eu": ["Copreședinte · Prahova", "Coordonare · IT"],
                           "@ion.pop:cusens.eu": ["Vicepreședinte · Prahova"]]
    
    init() {
        clientProxy = ClientProxyMock(.init(userID: "@ana.pop:cusens.eu"))
        clientProxy.staticRoomSummaryProvider = RoomSummaryProviderMock(.init(state: .loaded(rooms)))
        clientProxy.alternateRoomSummaryProvider = RoomSummaryProviderMock(.init(state: .loaded(rooms)))
        clientProxy.roomSummaryForIdentifierClosure = { [rooms] id in rooms.first { $0.id == id } }
        let spaceService = SpaceServiceProxyMock(.init())
        spaceService.spaceFilterPublisher = spaces.asCurrentValuePublisher()
        clientProxy.spaceService = spaceService
        userSession = UserSessionMock(.init(clientProxy: clientProxy, userSettings: .mock()))
        
        Roles.shared.byPerson = offices
        Roles.shared.profiles.keep(Dictionary(uniqueKeysWithValues: [UserProfile.ana, .maria, .ion, .dan].map { ($0.id, $0) }))
    }
    
    isolated deinit {
        Roles.shared.byPerson = [:]
        Roles.shared.profiles.forget()
    }
    
    // MARK: - Finding chats
    
    @Test("Rooms are found by their branch, private chats by the person's office", arguments: [
        ("anunturi cluj", ["cluj"]),
        ("filiala cluj", ["cluj"]),
        ("copresedinte prahova", ["maria"]),
        ("coordonare it", ["maria"]),
        ("anunturi", []),
        ("Dan", [])
    ])
    func filter(query: String, otherRoomIDs: [String]) {
        showBranches()
        
        #expect(clientProxy.roomFilter(searchQuery: query) == .search(query: query, otherRoomIDs: Set(otherRoomIDs)))
    }
    
    @Test("A private chat that the other person left or hasn't joined yet doesn't count as one with the person")
    func alone() {
        var room = rooms[3]
        #expect(room.person == .maria)
        
        room.joinedMembersCount = 1
        #expect(room.person == nil)
    }
    
    // MARK: - The search tab
    
    @Test("Someone with the office is offered below the chats, unless there is a private chat already")
    func searchPeople() async throws {
        let viewModel = makeSearchViewModel()
        #expect(viewModel.context.viewState.people.isEmpty)
        
        let prahova = deferFulfillment(viewModel.context.observe(\.viewState.results)) { $0.map(\.title) == ["Maria Pop", "Ion Pop"] }
        viewModel.context.searchQuery = "Prahova"
        try await prahova.fulfill()
        #expect(viewModel.context.viewState.rooms.map(\.id) == ["maria"])
        #expect(viewModel.context.viewState.people.map(\.id) == ["@maria.pop:cusens.eu", "@ion.pop:cusens.eu"])
        #expect(!viewModel.context.viewState.isLoadingPeople)
        
        let nobody = deferFulfillment(viewModel.context.observe(\.viewState.results)) { $0.isEmpty }
        viewModel.context.searchQuery = ""
        try await nobody.fulfill()
    }
    
    @Test("A search from before the branches and offices were there finds them once they are")
    func searchAgain() async throws {
        Roles.shared.byPerson = [:]
        let viewModel = makeSearchViewModel()
        let nothing = deferFulfillment(viewModel.context.observe(\.viewState.searchedQueries)) { !$0.isEmpty }
        viewModel.context.searchQuery = "iasi"
        try await nothing.fulfill()
        #expect(viewModel.context.viewState.results.isEmpty)
        
        let room = deferFulfillment(viewModel.context.observe(\.viewState.results)) { $0.map(\.id) == ["iasi"] }
        showBranches()
        try await room.fulfill()
        
        let nobody = deferFulfillment(viewModel.context.observe(\.viewState.results)) { $0.isEmpty }
        viewModel.context.searchQuery = "vicepresedinte prahova"
        try await nobody.fulfill()
        
        let ion = deferFulfillment(viewModel.context.observe(\.viewState.results)) { $0.map(\.title) == ["Ion Pop"] }
        Roles.shared.byPerson = offices
        try await ion.fulfill()
        #expect(!viewModel.context.viewState.isLoadingRooms)
    }
    
    @Test("Members don't find themselves")
    func searchOwnOffice() async throws {
        let viewModel = makeSearchViewModel()
        let isLoaded = deferFulfillment(viewModel.context.observe(\.viewState.searchedQueries)) { !$0.isEmpty }
        viewModel.context.searchQuery = "copresedinte cluj"
        try await isLoaded.fulfill()
        
        let isDone = deferFulfillment(viewModel.context.observe(\.viewState.isLoadingPeople)) { !$0 }
        try await isDone.fulfill()
        #expect(viewModel.context.viewState.people.isEmpty)
    }
    
    @Test("A tap on someone without a private chat opens their profile and keeps the search")
    func selectPerson() async throws {
        let viewModel = makeSearchViewModel()
        let ion = deferFulfillment(viewModel.context.observe(\.viewState.otherPeople)) { $0.map(\.title) == ["Ion Pop"] }
        viewModel.context.searchQuery = "vicepresedinte prahova"
        try await ion.fulfill()
        
        let profile = deferFulfillment(viewModel.actionsPublisher) { $0.presentedUserID == "@ion.pop:cusens.eu" }
        try viewModel.context.send(viewAction: #require(viewModel.context.viewState.otherPeople.first).selection)
        try await profile.fulfill()
        #expect(userSession.userSettings.account.searchBreadcrumbs == [.query("vicepresedinte prahova")])
    }
    
    @Test("Rooms show their branch, also when the branches load later, and otherwise their address")
    func searchDescriptions() async throws {
        let viewModel = makeSearchViewModel()
        userSession.userSettings.account.searchBreadcrumbs = [.room(roomID: "iasi")]
        let rooms = deferFulfillment(viewModel.context.observe(\.viewState.rooms)) { $0.map(\.description) == ["#anunturi-cluj", ""] }
        viewModel.context.searchQuery = "Anunțuri"
        try await rooms.fulfill()
        
        let branches = deferFulfillment(viewModel.context.observe(\.viewState.rooms)) { $0.map(\.description) == ["Filiala Cluj", "Filiala Iași"] }
        showBranches()
        try await branches.fulfill()
        #expect(viewModel.context.viewState.breadcrumbs == [.room(SearchScreenRoom(self.rooms[1], spaceNames: ["iasi": "Filiala Iași"]))])
    }
    
    @Test("A found message names the branch after the room, but not after a person")
    func messages() async throws {
        let results = CurrentValueSubject<[SearchServiceResult], Never>([])
        let searchService = SearchServiceProxyMock()
        searchService.resultsPublisher = results.asCurrentValuePublisher()
        searchService.paginationStatePublisher = .init(.idle(endReached: true))
        clientProxy.searchService = searchService
        spaces.send([.init(room: .mock(id: "s1", name: "Filiala Cluj", isSpace: true, joinedMembersCount: 40), level: 0, descendants: ["cluj", "maria"])])
        let viewModel = makeSearchViewModel()
        // The empty search of the start would clear the messages again.
        let isSearching = deferFulfillment(viewModel.context.observe(\.viewState.searchedQueries)) { !$0.isEmpty }
        viewModel.context.searchQuery = "Salut"
        try await isSearching.fulfill()
        
        let messages = deferFulfillment(viewModel.context.observe(\.viewState.messages)) { $0.map(\.roomName) == ["Anunțuri · Cluj", "Maria Pop"] }
        results.send(["cluj", "maria"].map { roomID in
            SearchServiceResult(roomID: roomID, eventID: roomID, sender: .init(id: UserProfile.maria.id),
                                content: .message(.text(.init(body: "Salut!"))), timestamp: .now)
        })
        try await messages.fulfill()
    }
    
    // MARK: - Forwarding and sharing
    
    @Test("Forwarding shows the branch of a room and the office of a person, the one that the search was for")
    func forwarding() async throws {
        showBranches()
        let viewModel = MessageForwardingScreenViewModel(forwardingPayload: .init(ids: [], roomID: "", contents: []),
                                                         userSession: userSession,
                                                         roomSummaryProvider: RoomSummaryProviderMock(.init(state: .loaded(rooms))),
                                                         userIndicatorController: UserIndicatorControllerMock())
        #expect(viewModel.context.viewState.rooms.map(\.description) == ["Filiala Cluj", "Filiala Iași", "#general", "Copreședinte · Prahova", ""])
        
        let maria = deferFulfillment(viewModel.context.$viewState) { $0.rooms.map(\.description) == ["Coordonare · IT"] }
        viewModel.context.searchQuery = "coordonare it"
        try await maria.fulfill()
    }
    
    @Test("Sharing shows the branches, also when they load after the app was opened for it, and searches again")
    func sharing() async throws {
        let viewModel = makeShareViewModel()
        #expect(viewModel.context.viewState.rooms.map(\.description) == ["#anunturi-cluj", L10n.commonMemberCount(2), "#general", "Copreședinte · Prahova", ""])
        
        let nothing = deferFulfillment(viewModel.context.$viewState) { $0.showsNoResults }
        viewModel.context.searchQuery = "anunturi iasi"
        try await nothing.fulfill()
        
        let iasi = deferFulfillment(viewModel.context.$viewState) { $0.rooms.map(\.description) == ["Filiala Iași"] }
        showBranches()
        try await iasi.fulfill()
        
        let again = deferFulfillment(viewModel.context.$viewState) { $0.showsNoResults }
        viewModel.context.searchQuery = "secretar vaslui"
        try await again.fulfill()
        
        let maria = deferFulfillment(viewModel.context.$viewState) { $0.rooms.map(\.description) == ["Secretar · Vaslui"] }
        Roles.shared.byPerson = ["@maria.pop:cusens.eu": ["Secretar · Vaslui"]]
        try await maria.fulfill()
    }
    
    @Test("Names that people typed don't appear where the offices are")
    func groupWithoutName() {
        let group = RoomSummary.mock(id: "group", name: "Grup")
        
        #expect(group.listDescription(spaceNames: [:], searchQuery: "") == L10n.commonMemberCount(Int(group.activeMembersCount)))
    }
    
    @Test("Two picked rooms with the same name show their branches instead")
    func pickedRooms() {
        let cluj = RoomSelectionRoom(id: "cluj", title: "Anunțuri", description: "Filiala Cluj", avatar: .room(id: "cluj", name: nil, avatarURL: nil))
        let iasi = RoomSelectionRoom(id: "iasi", title: "Anunțuri", description: "", avatar: .room(id: "iasi", name: nil, avatarURL: nil))
        
        #expect([cluj].shortTitle(of: cluj) == "Anunțuri")
        #expect([cluj, iasi].map([cluj, iasi].shortTitle) == ["Cluj", "Anunțuri"])
    }
    
    // MARK: - Starting a chat, inviting, member lists
    
    @Test("People with the office come before those who typed it into their name, and nobody appears twice")
    func startChat() async throws {
        let typed = UserProfile(userID: "@isteata:cusens.eu", displayName: "Copreședinte Prahova")
        clientProxy.searchUsersSearchTermLimitReturnValue = .success(.init(results: [typed, .maria], limited: false))
        let service = UserDiscoveryService(clientProxy: clientProxy)
        
        #expect(try await service.searchProfiles(with: "copresedinte prahova").get() == [.maria, typed])
        #expect(UserProfile.maria.officeDescription(searchQuery: "IT") == "Coordonare · IT")
        #expect(typed.officeDescription(searchQuery: "copresedinte prahova") == nil)
    }
    
    @Test("People with the office are found even if the server's search fails, but not the member")
    func startChatWithoutSearch() async throws {
        clientProxy.searchUsersSearchTermLimitReturnValue = .failure(.sdkError(ClientProxyMockError.generic))
        let service = UserDiscoveryService(clientProxy: clientProxy)
        
        #expect(try await service.searchProfiles(with: "copresedinte").get() == [.maria])
    }
    
    @Test("The member list finds people by their office", arguments: [("copresedinte prahova", true), ("maria it", true), ("copresedinte cluj", false)])
    func memberList(query: String, isFound: Bool) {
        let maria = RoomMemberDetails(withProxy: RoomMemberProxyMock(with: .init(userID: "@maria.pop:cusens.eu", displayName: "Maria Pop", membership: .join)))
        
        #expect(maria.matches(searchQuery: query) == isFound)
    }
    
    // MARK: - Helpers
    
    private func showBranches() {
        spaces.send([.init(room: .mock(id: "s1", name: "Filiala Cluj", isSpace: true, joinedMembersCount: 40), level: 0, descendants: ["cluj"]),
                     .init(room: .mock(id: "s2", name: "Filiala Iași", isSpace: true, joinedMembersCount: 30), level: 0, descendants: ["iasi"])])
    }
    
    private func makeSearchViewModel() -> SearchScreenViewModel {
        SearchScreenViewModel(roomSummaryProvider: RoomSummaryProviderMock(.init(state: .loaded(rooms))),
                              userSession: userSession,
                              userIndicatorController: UserIndicatorControllerMock())
    }
    
    private func makeShareViewModel() -> RoomSelectionScreenViewModel {
        RoomSelectionScreenViewModel(payload: .text(roomID: nil, text: "Salut!"),
                                     userSession: userSession,
                                     sessionsPublisher: .init([userSession]),
                                     appMediator: AppMediatorMock(.init()),
                                     userIndicatorController: UserIndicatorControllerMock())
    }
}

private extension UserProfile {
    static let ana = UserProfile(userID: "@ana.pop:cusens.eu", displayName: "Ana Pop")
    static let maria = UserProfile(userID: "@maria.pop:cusens.eu", displayName: "Maria Pop")
    static let ion = UserProfile(userID: "@ion.pop:cusens.eu", displayName: "Ion Pop")
    static let dan = UserProfile(userID: "@dan.pop:cusens.eu", displayName: "Dan Pop")
}

private extension SearchScreenViewModelAction {
    var presentedUserID: String? {
        if case .presentPerson(let userID) = self { userID } else { nil }
    }
}
