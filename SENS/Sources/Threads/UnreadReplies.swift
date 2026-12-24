//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// How many replies a member hasn't read.
nonisolated struct UnreadReplies: Codable, Equatable {
    var notifications: UInt = 0
    var mentions: UInt = 0
    
    static func + (left: Self, right: Self) -> Self {
        .init(notifications: left.notifications + right.notifications, mentions: left.mentions + right.mentions)
    }
    
    /// Never less than none.
    static func - (left: Self, right: Self) -> Self {
        .init(notifications: left.notifications - min(left.notifications, right.notifications),
              mentions: left.mentions - min(left.mentions, right.mentions))
    }
    
    func capped(at limit: Self) -> Self {
        .init(notifications: min(notifications, limit.notifications), mentions: min(mentions, limit.mentions))
    }
}
