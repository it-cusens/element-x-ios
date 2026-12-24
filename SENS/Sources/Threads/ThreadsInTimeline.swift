//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// Says that there are unread replies.
struct UnreadRepliesDot: View {
    var body: some View {
        Circle()
            .fill(Color.compound.iconAccentPrimary)
            .frame(width: 10, height: 10)
            .accessibilityLabel(L10n.a11yNotificationsNewMessages)
    }
}

extension TimelineViewState {
    /// Whether to show the button that goes up to the message that started the thread.
    var shouldShowJumpToThreadStart: Bool {
        timelineKind.isThread && !bindings.isThreadStartVisible && timelineState.itemViewStates.contains { $0.identifier.eventID != nil }
    }
    
    /// The line under a message that started a thread, with the server's numbers where the library's are wrong.
    ///
    /// The library counts only the replies that have reached this phone. After a read receipt from another device it can
    /// have no numbers at all, and never gets them. It has nothing for older messages once the app is opened again.
    func threadSummary(_ summary: TimelineItemThreadSummary?, for itemID: TimelineItemIdentifier) -> TimelineItemThreadSummary? {
        guard let eventID = itemID.eventID, let thread = threadsOnServer[eventID] else { return summary }
        
        if case .loaded(let senderID, let sender, let latestEventContent, let numberOfReplies) = summary {
            return .loaded(senderID: senderID,
                           sender: sender,
                           latestEventContent: latestEventContent,
                           numberOfReplies: max(numberOfReplies, thread.numberOfReplies))
        }
        
        let senderID = thread.latestReply.senderID
        let displayName = members[senderID]?.displayName
        return .loaded(senderID: senderID,
                       sender: .init(id: senderID,
                                     displayName: displayName ?? ShortAddress.of(senderID),
                                     isDisplayNameAmbiguous: displayName != nil && members.contains { $0.key != senderID && $0.value.displayName == displayName },
                                     avatarURL: members[senderID]?.avatarURL),
                       latestEventContent: .message(.text(.init(body: thread.latestReply.body ?? ""))),
                       numberOfReplies: thread.numberOfReplies)
    }
}
