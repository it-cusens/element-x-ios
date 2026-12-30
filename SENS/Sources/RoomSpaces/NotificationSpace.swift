//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

nonisolated extension NotificationItemProxyProtocol {
    /// The room as notifications and calls name it, for example "Anunțuri · Cluj".
    /// - Parameter spaceNames: The name of the space that each room belongs to, by the room's ID.
    func roomNameWithSpace(_ spaceNames: [String: String]) -> String {
        guard !isDM, let spaceName = spaceNames[roomID], !isRoomSpace else { return roomDisplayName }
        return roomDisplayName.withSpaceName(spaceName)
    }
}

nonisolated extension String {
    /// A room's name with the one of its space, for example "Anunțuri · Cluj". The line is short, so "Filiala" is left out.
    func withSpaceName(_ spaceName: String) -> String {
        let shortName = spaceName.withoutBranchWord
        // Whole words only: "Dezvoltare" doesn't name the branch Olt.
        let isNamed = " \(self) ".localizedStandardContains(" \(shortName) ")
        return isNamed ? self : "\(self) · \(shortName)"
    }
    
    /// "Cluj" for the space "Filiala Cluj".
    var withoutBranchWord: String {
        isBranch ? String(dropFirst(Self.branchWord.count)) : self
    }
    
    /// Whether a space with this name belongs to a branch. No other space of ours starts with the word.
    var isBranch: Bool {
        hasPrefix(Self.branchWord)
    }
    
    private static let branchWord = "Filiala "
}
