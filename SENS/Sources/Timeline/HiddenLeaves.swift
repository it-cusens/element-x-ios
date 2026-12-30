//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import MatrixRustSDK

nonisolated extension [TimelineItemProxy] {
    /// Without the people who left by themselves, as in our Element on the web, and without the dates of days on which nothing else happened.
    ///
    /// The SDK can leave out new names, new pictures and joining by itself (`JoinedRoomProxy`), but not leaving:
    /// its filter also takes out the people who were removed, and that should still show.
    var withoutLeaves: [TimelineItemProxy] {
        let shownItems = filter { !$0.isLeave }
        guard shownItems.count != count else { return self }
        
        var result = [TimelineItemProxy]()
        var dayHasEvents = false
        for item in shownItems.reversed() {
            if item.isDate {
                if dayHasEvents { result.append(item) }
                dayHasEvents = false
            } else {
                if item.isEvent { dayHasEvents = true }
                result.append(item)
            }
        }
        return result.reversed()
    }
    
    /// The event up to which everything is read can be a hidden leave. Then it's the closest message before it, because the button
    /// that jumps to new messages would otherwise look for an event that never shows up.
    func shownReadEventID(for eventID: String?) -> String? {
        guard let eventID, let index = lastIndex(where: { $0.eventID == eventID }), self[index].isLeave else { return eventID }
        return self[..<index].last { $0.isMessage }?.eventID
    }
}

private nonisolated extension TimelineItemProxy {
    var eventID: String? {
        guard case .event(let event) = self else { return nil }
        return event.id.eventID
    }
    
    var isMessage: Bool {
        guard case .event(let event) = self, case .msgLike = event.content else { return false }
        return eventID != nil
    }
    
    var isLeave: Bool {
        guard case .event(let event) = self, case .roomMembership(_, _, let change, _) = event.content else { return false }
        return switch change {
        case .left, .invitationRejected, .knockRetracted: true
        default: false
        }
    }
    
    var isDate: Bool {
        guard case .virtual(.dateDivider, _) = self else { return false }
        return true
    }
}
