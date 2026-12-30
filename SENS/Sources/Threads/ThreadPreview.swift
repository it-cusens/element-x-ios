//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK

nonisolated extension RoomEventStringBuilder {
    /// The line for a message whose sender stands above it already, so without their name in front. Like the lines that have the name, it has no links.
    func buildAttributedStringWithoutSender(for content: TimelineItemContent, sender: TimelineItemSender, isOutgoing: Bool) -> AttributedString? {
        let messageBuilder = RoomMessageEventStringBuilder(attributedStringBuilder: messageEventStringBuilder.attributedStringBuilder, style: .plain)
        let builder = RoomEventStringBuilder(stateEventStringBuilder: stateEventStringBuilder, messageEventStringBuilder: messageBuilder, shouldPrefixSenderName: false)
        return builder.buildAttributedString(for: content, sender: sender, isOutgoing: isOutgoing)
            .map { AttributedString($0.string.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
}
