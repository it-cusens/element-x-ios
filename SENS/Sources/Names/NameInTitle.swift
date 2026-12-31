//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK

nonisolated extension RoomEventStringBuilder {
    /// The line for a message in a list, without its sender's name in front if the title above it is that name already.
    func buildAttributedString(for content: TimelineItemContent, sender: TimelineItemSender, isOutgoing: Bool, isSenderInTitle: Bool) -> AttributedString? {
        let line = buildAttributedString(for: content, sender: sender, isOutgoing: isOutgoing)
        let prefix = "\(isOutgoing ? L10n.commonYou : sender.nameInLists): "
        guard isSenderInTitle, let line, line.string.hasPrefix(prefix) else { return line }
        return AttributedString(String(line.string.dropFirst(prefix.count)))
    }
}

nonisolated extension RoomInfo {
    /// Whether the title is this person's name, letter for letter, as in a private chat.
    ///
    /// The title can also be a name or an address that someone gave the chat. For a stranger without a name it is only a part of their address.
    /// The name in front of the message is then the only sign of who wrote it, so it has to stay.
    func isTitled(withNameOf sender: TimelineItemSender) -> Bool {
        isDirect && activeMembersCount <= 2 && heroes.map(\.userId) == [sender.id] && displayName == sender.nameInLists
    }
}

private nonisolated extension TimelineItemSender {
    /// The name that `RoomEventStringBuilder` puts in front of a message.
    var nameInLists: String {
        disambiguatedDisplayName ?? id
    }
}
