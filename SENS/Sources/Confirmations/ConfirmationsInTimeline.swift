//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

// The places in Element's timeline where members ask for confirmations.

extension RoomInfoProxyProtocol {
    /// Whether the member can ask for confirmations here. Not in private chats, and not where the readers couldn't answer.
    var offersReadConfirmation: Bool {
        guard !isDM, !ownUserWritesOnlyInThreads, let powerLevels else { return false }
        return powerLevels.canOwnUserSendMessage(isEncrypted: isEncrypted)
            && powerLevels.canOrdinaryMember(sendMessage: isEncrypted ? .roomEncrypted : .unstablePollResponse)
    }
}

/// What the timeline knows about confirmations.
struct ConfirmationsState {
    /// Whether the member can ask for them here.
    var isOffered = false
    /// Everyone in the conversation, without our bot.
    var readerIDs: [String] = []
    /// The members of each branch who are in the conversation, by the name of the branch's space.
    var loadBranches: () async -> [String: [String]] = { [:] }
    /// Everyone who has confirmed the announcement of a request. `nil` if the server can't say.
    var loadConfirmations: (_ requestID: String) async -> Set<String>? = { _ in nil }
}

extension ConfirmationsState {
    init(client: ClientProxyProtocol, room: JoinedRoomProxyProtocol) {
        self.init(loadBranches: { await client.branches(roomID: room.id) },
                  loadConfirmations: { requestID in
                      guard room.infoPublisher.value.isKnownUnencrypted else { return nil }
                      return await client.readConfirmations.confirmations(of: requestID, roomID: room.id)
                  })
    }
}

extension TimelineViewState {
    /// Whether the conversation is loaded up to its newest message. A part around an older message isn't, and lacks later confirmations.
    var hasNewestMessages: Bool {
        timelineState.isLive || timelineState.paginationState.forward == .endReached
    }
    
    /// Who has confirmed an announcement of this member's, and who hasn't. `nil` until it's clear who is in the conversation.
    func readers(confirmations userIDs: Set<String>) -> Readers? {
        guard !confirmations.readerIDs.isEmpty else { return nil }
        return Readers(confirmations.readerIDs.filter { $0 != ownUserID }, confirmations: userIDs)
    }
    
    func sortedByName(_ readers: Readers) -> Readers {
        let names = readers.all.map { ($0, members[$0]?.displayName ?? ShortAddress.of($0)) }
        return Readers(names.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }.map(\.0), confirmations: Set(readers.confirmed))
    }
}

extension [RoomMemberProxyProtocol] {
    /// Those who read what's written in a conversation. Our bot is in many of them.
    var readerIDs: [String] {
        filter { $0.membership == .join && $0.userID != SENSConfiguration.rolesWriter }.map(\.userID)
    }
}

extension ClientProxyProtocol {
    /// The members of each branch who are in a conversation. Empty in a branch's own rooms, where everyone is from the same one.
    func branches(roomID: String) async -> [String: [String]] {
        if let spaceName = spaceNames[roomID], spaceName.withoutBranchWord != spaceName { return [:] }
        return await readConfirmations.branches(roomID: roomID)
    }
}

extension ReadConfirmation.Announcement {
    /// The member's own message in a conversation, unless it's one that nobody can read.
    init?(_ item: EventBasedTimelineItemProtocol) {
        guard item.isOutgoing, !item.properties.isThreaded, !item.isGIF, let eventID = item.id.eventID,
              let message = item as? EventBasedMessageTimelineItemProtocol else { return nil }
        if message.supportsMediaCaption {
            self.init(eventID: eventID, text: message.mediaCaption)
        } else if message is TextRoomTimelineItem {
            self.init(eventID: eventID, text: message.body)
        } else {
            return nil
        }
    }
}

extension TimelineItemMenuActionProvider {
    /// "Ask people to confirm", for the member's own messages in the conversation itself.
    func confirmationActions(for item: EventBasedTimelineItemProtocol) -> [TimelineItemMenuAction] {
        guard offersReadConfirmation, timelineKind == .live || timelineKind == .detached,
              let announcement = ReadConfirmation.Announcement(item) else { return [] }
        return [.askForConfirmation(announcement)]
    }
}

nonisolated extension Poll {
    /// Whether the poll has a card of ours, which Element's form for polls can't change.
    var isCard: Bool {
        eventCard != nil || isReadConfirmation
    }
}
