//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// The part of a conversation that has been read so far.
nonisolated struct ReadMessages {
    /// The newest first.
    private(set) var messages = [RoomMessage]()
    /// How many messages this device has no key for. The ones from before the member joined don't count, as no device can read them.
    private(set) var unreadableCount = 0
    private(set) var oldestDate: Date?
    /// Whether it goes back to the first message that the member may read.
    private(set) var isWhole = false
    
    /// What each event says. If that changes, for example because the key for it has arrived, the timeline has a new object for it.
    private var known = [ObjectIdentifier: (event: EventTimelineItemProxy, message: RoomMessage?)]()
    
    /// - Parameter items: The whole timeline as it is now, the oldest first.
    @concurrent func updated(with items: [TimelineItemProxy]) async -> ReadMessages {
        var updated = ReadMessages()
        for item in items.reversed() {
            switch item {
            case .event(let event):
                let id = ObjectIdentifier(event)
                let message = if let known = known[id] { known.message } else { RoomMessage(event) }
                updated.known[id] = (event, message)
                updated.oldestDate = event.timestamp
                if let message { updated.messages.append(message) }
                if event.isUnreadable { updated.unreadableCount += 1 }
            case .virtual(.timelineStart, _):
                updated.isWhole = true
            case .virtual, .unknown:
                break
            }
        }
        return updated
    }
    
    @concurrent func messages(matching search: MessageSearch) async -> [RoomMessage] {
        messages.filter { search.matches($0.words) }
    }
}

private nonisolated extension EventTimelineItemProxy {
    var isUnreadable: Bool {
        guard case .msgLike(let content) = content, case .unableToDecrypt(let message) = content.kind else { return false }
        if case .megolmV1AesSha2(_, .sentBeforeWeJoined) = message { return false }
        return true
    }
}
