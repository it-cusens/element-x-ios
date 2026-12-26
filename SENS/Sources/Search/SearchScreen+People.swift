//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import SwiftUI

extension SearchScreenRoom {
    /// Someone found by their office, as a row like the one of a private chat.
    init(_ person: UserProfile) {
        id = person.id
        title = person.displayName ?? ShortAddress.of(person.id)
        description = ""
        avatar = .heroes([person])
        userID = person.id
    }
    
    /// What a tap does: it opens the chat, or the profile of someone without one.
    var selection: SearchScreenViewAction {
        id == userID ? .selectPerson(userID: id) : .selectRoom(roomID: id)
    }
}

extension SearchScreenViewState {
    /// Everything that a search for chats shows, from top to bottom.
    var results: [SearchScreenRoom] {
        rooms + otherPeople
    }
    
    /// The people found by their office who have no private chat above.
    var otherPeople: [SearchScreenRoom] {
        let userIDs = Set(rooms.compactMap(\.userID))
        return people.filter { !userIDs.contains($0.id) }
    }
}

// MARK: - Previews

struct SearchByOffice_Previews: PreviewProvider {
    private static let maria = UserProfile(userID: "@maria.pop:cusens.eu", displayName: "Maria Pop")
    private static let ion = UserProfile(userID: "@ion.pop:cusens.eu", displayName: "Alexandru-Ioan Popescu-Constantinescu")
    private static let dan = UserProfile(userID: "@dan.pop:cusens.eu", displayName: "Dan Pop")
    
    // The screens don't keep their view models.
    private static let prahova = makeSearch(for: "Prahova")
    private static let vicePresident = makeSearch(for: "vicepresedinte prahova")
    private static let sharing = {
        let userSession = makeUserSession()
        return RoomSelectionScreenViewModel(payload: .text(roomID: nil, text: ""),
                                            userSession: userSession,
                                            sessionsPublisher: .init([userSession]),
                                            appMediator: AppMediatorMock(.init()),
                                            userIndicatorController: UserIndicatorControllerMock())
    }()
    
    static var previews: some View {
        ElementNavigationStack { SearchScreen(context: prahova.context) }
            .previewDisplayName("Chats and people")
        ElementNavigationStack { SearchScreen(context: prahova.context) }
            .dynamicTypeSize(.accessibility3)
            .previewDisplayName("Large text")
        ElementNavigationStack { SearchScreen(context: vicePresident.context) }
            .previewDisplayName("People only")
        ElementNavigationStack { RoomSelectionScreen(context: sharing.context) }
            .previewDisplayName("Sharing")
    }
    
    private static func makeSearch(for query: String) -> SearchScreenViewModel {
        let userSession = makeUserSession()
        return SearchScreenViewModel(roomSummaryProvider: userSession.clientProxy.alternateRoomSummaryProvider,
                                     userSession: userSession,
                                     userIndicatorController: UserIndicatorControllerMock(),
                                     initialSearchQuery: query)
    }
    
    /// Also gives the people their offices.
    private static func makeUserSession() -> UserSessionMock {
        Roles.shared.byPerson = [maria.id: ["Copreședinte · Prahova", "Coordonare · IT"],
                                 ion.id: ["Vicepreședinte · Prahova"],
                                 dan.id: ["Consiliul Filialei · Prahova"]]
        Roles.shared.profiles.keep([maria.id: maria, ion.id: ion, dan.id: dan])
        
        let rooms: [RoomSummary] = [.mock(id: "1", name: "Anunțuri"), .mock(id: "2", name: "General"), .mock(id: "3", name: "Maria Pop", person: maria)]
        let space = SpaceServiceFilter(room: .mock(id: "s", name: "Filiala Prahova", isSpace: true), level: 0, descendants: ["1", "2"])
        let clientProxy = ClientProxyMock(.init(spaceServiceConfiguration: .init(spaceFilters: [space])))
        clientProxy.staticRoomSummaryProvider = RoomSummaryProviderMock(.init(state: .loaded(rooms)))
        clientProxy.alternateRoomSummaryProvider = RoomSummaryProviderMock(.init(state: .loaded(rooms)))
        return UserSessionMock(.init(clientProxy: clientProxy))
    }
}
