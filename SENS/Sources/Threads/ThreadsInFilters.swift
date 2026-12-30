//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import MatrixRustSDK

// "Unread" and "Mentions" above the conversation list. The library's filters leave out replies in threads, so they would hide
// a conversation that has a dot or an "@" in the list.

extension MemberThreads {
    /// The conversations that belong under these filters because of replies in threads.
    func rooms(for filters: Set<RoomListFilter>) -> [RoomListFilter: Set<String>] {
        var rooms = [RoomListFilter: Set<String>]()
        for filter in filters where filter == .unreads || filter == .mentions {
            rooms[filter] = Set(unreadPublisher.value.keys.filter { roomID in
                let replies = unseenReplies(roomID: roomID)
                return (filter == .mentions ? replies.mentions : replies.notifications) > 0
            })
        }
        return rooms.filter { !$0.value.isEmpty }
    }
}

extension RoomListFilter {
    /// The library's filter, which also lets the given conversations through.
    func rustFilter(or roomIDs: Set<String>?) -> RoomListEntriesDynamicFilterKind {
        guard let roomIDs, !roomIDs.isEmpty else { return rustFilter }
        return .any(filters: [rustFilter, .identifiers(identifiers: roomIDs.sorted())])
    }
}
