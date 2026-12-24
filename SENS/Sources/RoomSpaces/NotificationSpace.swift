//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

nonisolated extension NotificationItemProxyProtocol {
    /// The room as notifications and calls name it, for example "Anunțuri · Cluj". The line is short, so "Filiala" is left out.
    /// - Parameter spaceNames: The name of the space that each room belongs to, by the room's ID.
    func roomNameWithSpace(_ spaceNames: [String: String]) -> String {
        guard !isDM, let spaceName = spaceNames[roomID], !isRoomSpace else { return roomDisplayName }
        
        let branch = "Filiala "
        let shortName = spaceName.hasPrefix(branch) ? String(spaceName.dropFirst(branch.count)) : spaceName
        // Whole words only: "Dezvoltare" doesn't name the branch Olt.
        let isNamed = " \(roomDisplayName) ".localizedStandardContains(" \(shortName) ")
        return isNamed ? roomDisplayName : "\(roomDisplayName) · \(shortName)"
    }
}
