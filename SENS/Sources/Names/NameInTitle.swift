//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK

nonisolated extension RoomEventStringBuilder {
    /// The line for a message in a list, without its sender's name in front if the title above it is that name already. Either way, it has no links.
    func buildAttributedString(for content: TimelineItemContent, sender: TimelineItemSender, isOutgoing: Bool, isSenderInTitle: Bool) -> AttributedString? {
        guard isSenderInTitle else {
            return buildAttributedString(for: content, sender: sender, isOutgoing: isOutgoing)
        }
        let messageBuilder = RoomMessageEventStringBuilder(attributedStringBuilder: messageEventStringBuilder.attributedStringBuilder, style: .plain)
        let builder = RoomEventStringBuilder(stateEventStringBuilder: stateEventStringBuilder, messageEventStringBuilder: messageBuilder, shouldPrefixSenderName: false)
        return builder.buildAttributedString(for: content, sender: sender, isOutgoing: isOutgoing)
            .map { AttributedString($0.string.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
}

nonisolated extension RoomInfo {
    /// Whether the title is this person's name, as in a private chat. Not if the chat was given a name of its own or has a third person in it.
    func isTitled(withNameOf userID: String) -> Bool {
        isDirect && (rawName ?? "").isEmpty && activeMembersCount <= 2 && heroes.map(\.userId) == [userID]
    }
}
