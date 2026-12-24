//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

nonisolated extension RoomTimelineItemProperties {
    /// The mark beside a message's time, without the grey one. That one says that the key didn't come straight from the
    /// sender's device, but for example from the member's backup. On a new phone it stood beside every older message, and
    /// members can't do anything about it. The message's menu still explains it.
    var shownAuthenticity: EncryptionAuthenticity? {
        encryptionAuthenticity == .notGuaranteed(color: .gray) ? nil : encryptionAuthenticity
    }
}
