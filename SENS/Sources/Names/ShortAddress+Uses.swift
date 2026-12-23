//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

nonisolated extension ShortAddress {
    /// Whether a search finds this address. The server counts only once it's typed, otherwise "eu" and "sens" would find everyone.
    static func matches(_ address: String, searchQuery: String) -> Bool {
        let query = searchQuery.hasPrefix("@") ? String(searchQuery.dropFirst()) : searchQuery
        guard !query.isEmpty else { return true }
        return (query.contains(":") ? address : of(address)).localizedStandardContains(query)
    }
    
    /// A mention of someone whose name isn't known, for example after they left the room.
    static func mention(_ userID: String) -> String {
        let address = of(userID)
        return address == userID ? userID : "@\(address)"
    }
}
