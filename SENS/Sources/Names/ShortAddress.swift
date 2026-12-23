//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// What members see instead of a Matrix address, for example to tell people with the same name apart.
nonisolated enum ShortAddress {
    /// `maria.pop` for a person and `#general` for a room on our server. On other servers the full address stays,
    /// because those are strangers.
    static func of(_ address: String) -> String {
        let server = ":\(SENSConfiguration.serverName)"
        guard address.hasPrefix("@") || address.hasPrefix("#"), address.hasSuffix(server) else { return address }
        
        let short = address.dropLast(server.count)
        return String(short.first == "@" ? short.dropFirst() : short)
    }
}
