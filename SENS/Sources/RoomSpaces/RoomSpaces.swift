//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

// Every branch has rooms with the same name, for example "Anunțuri". The room list shows the space under it.

extension [SpaceServiceFilter] {
    /// The name of the space that each room belongs to, by the room's ID.
    var spaceNames: [String: String] {
        var names = [String: String]()
        // The smallest space comes last and wins: a branch has fewer members than SENS General, which has everyone.
        for space in sorted(by: { $0.room.joinedMembersCount > $1.room.joinedMembersCount }) {
            for roomID in space.descendants where roomID != space.room.id {
                names[roomID] = space.room.name
            }
        }
        return names
    }
}

extension HomeScreenRoom {
    /// What VoiceOver reads first, so that the space comes before the time and the last message.
    var nameWithSpace: String {
        spaceName.map { "\(name), \($0)" } ?? name
    }
}

/// The space that a room belongs to, under the room's name, with the symbol of the tab for spaces. "Filiala" is left out, as in notifications.
struct RoomSpaceLabel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    
    let name: String
    
    var body: some View {
        HStack(spacing: 5) {
            CompoundIcon(\.space, size: .custom(15), relativeTo: .compound.bodyMD)
            
            Text(name.withoutBranchWord)
                .font(.compound.bodyMD.weight(.medium))
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                .multilineTextAlignment(.leading)
        }
        .foregroundStyle(SpaceGroup(spaceName: name).text.color)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true) // The room's name says it already, see `nameWithSpace`.
    }
}

extension PlaceholderAvatarImage {
    /// The letter in place of a space's picture, with the colours of its name in the room list. A branch has the letter of its place.
    init(spaceName: String?, contentID: String) {
        let group = SpaceGroup(spaceName: spaceName ?? "")
        self.init(name: spaceName?.withoutBranchWord,
                  contentID: contentID,
                  color: DecorativeColor(background: group.background.color, text: group.text.color))
    }
}

// MARK: - Previews

struct RoomSpaceLabel_Previews: PreviewProvider {
    static var previews: some View {
        rooms
            .previewDisplayName("Rooms")
        rooms
            .dynamicTypeSize(.accessibility3)
            .previewDisplayName("Large text")
    }
    
    private static var rooms: some View {
        VStack(spacing: 0) {
            cell("Anunțuri", space: "Filiala Cluj", lastMessage: "Ne vedem joi la 18:00, la sediu. Cine poate aduce un proiector?")
            cell("Anunțuri", space: "Filiala Constanța", lastMessage: "Mulțumim tuturor celor care au venit sâmbătă!")
            cell("Anunțuri", space: "SENS General", lastMessage: "Programul întâlnirii naționale")
            cell("Anunțuri", space: "Comisie Exemplu", lastMessage: "Am pus propunerea pe Drive.")
            cell("Anunțuri", space: "Departament Model", lastMessage: "Mâine la 10 repornim serverul de test.")
            cell("Anunțuri", space: "Echipa de probă", lastMessage: "Ne vedem luni.")
            cell("Grup fără spațiu", space: nil, lastMessage: "Aici mesajul are loc pe două rânduri, ca în lista de până acum, fiindcă nu e nimic sub nume.")
        }
    }
    
    private static func cell(_ name: String, space: String?, lastMessage: String) -> some View {
        let room = HomeScreenRoom(id: name + (space ?? ""),
                                  roomID: nil,
                                  type: .room,
                                  badges: .init(isDotShown: false, notificationCount: 0, isMentionShown: false, isMuteShown: false, callBadgeType: .none),
                                  name: name,
                                  isDirect: false,
                                  isHighlighted: false,
                                  isFavourite: false,
                                  timestamp: "10:43",
                                  lastMessage: AttributedString(lastMessage),
                                  lastMessageState: nil,
                                  avatar: .room(id: name + (space ?? ""), name: name, avatarURL: nil),
                                  statusEmoji: nil,
                                  canonicalAlias: nil,
                                  isTombstoned: false,
                                  spaceName: space)
        return HomeScreenRoomCell(room: room, isSelected: false, mediaProvider: MediaProviderMock(.init())) { _ in }
    }
}
