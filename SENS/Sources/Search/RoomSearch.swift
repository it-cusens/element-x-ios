//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

extension ClientProxyProtocol {
    /// The name of the space that each room belongs to, by the room's ID.
    var spaceNames: [String: String] {
        spaceService.spaceFilterPublisher.value.spaceNames
    }
    
    /// Finds rooms by their name like Element, but also by their branch ("anunturi cluj"), and private chats by the person's office.
    func roomFilter(searchQuery: String) -> RoomSummaryProviderFilter {
        let search = SearchWords(searchQuery)
        let spaceNames = spaceNames
        let rooms = staticRoomSummaryProvider.roomListPublisher.value.filter { room in
            if let person = room.person {
                Roles.shared.find(person.id, name: room.name, searchQuery: searchQuery)
            } else {
                room.spaceName(in: spaceNames).map { search.find($0, name: room.name) } == true
            }
        }
        return .search(query: searchQuery, otherRoomIDs: Set(rooms.map(\.id)))
    }
}

extension RoomSummary {
    /// The other person in a private chat.
    var person: UserProfile? {
        isDirect && heroes.count == 1 ? heroes.first : nil
    }
    
    /// The branch that a room belongs to. Private chats belong to nobody else, even if someone added one to a space.
    func spaceName(in spaceNames: [String: String]) -> String? {
        isDirect ? nil : spaceNames[id]
    }
    
    /// The name of the room with the one of its branch, for example "Anunțuri · Cluj".
    func nameWithSpace(_ spaceNames: [String: String]) -> String {
        spaceName(in: spaceNames).map(name.withSpaceName) ?? name
    }
    
    /// The line under a room's name where members pick one: its branch, or the person's office in a private chat.
    func listDescription(spaceNames: [String: String], searchQuery: String) -> String {
        spaceName(in: spaceNames) ?? person?.officeDescription(searchQuery: searchQuery) ?? roomListDescription
    }
}

extension UserProfile {
    /// The office that a search found the person by, otherwise their highest one.
    func officeDescription(searchQuery: String) -> String? {
        Roles.shared.office(of: id, name: displayName, searchQuery: searchQuery)
    }
}

extension [RoomSelectionRoom] {
    /// What to write under a picked room, where one short line has to do: its name, or its branch if two of them have the same name.
    func shortTitle(of room: RoomSelectionRoom) -> String {
        let isOnly = count { $0.title == room.title } == 1
        return isOnly || room.description.isEmpty ? room.title : room.description.withoutBranchWord
    }
}
