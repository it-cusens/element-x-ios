//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

/// What kind of space it is, by its name. Each kind has a colour of its own, so that members see at a glance where a room belongs.
nonisolated enum SpaceGroup: CaseIterable {
    /// SENS General, which every member is in.
    case everyone
    case branch, commission, department, other
    
    init(spaceName: String) {
        self = if spaceName == "SENS General" {
            .everyone
        } else if spaceName.isBranch {
            .branch
        } else if spaceName.hasPrefix("Comisie ") {
            .commission
        } else if spaceName.hasPrefix("Departament ") {
            .department
        } else {
            .other
        }
    }
    
    /// The colour of the space's name in the room list, and of the letter in place of its picture.
    var text: Shade {
        switch self {
        case .everyone: .green
        case .branch: .branch
        case .commission: .commission
        case .department: .department
        case .other: .otherSpace
        }
    }
    
    /// The colour behind the letter.
    var background: Shade {
        switch self {
        case .everyone: .paleLeaf
        case .branch: .behindBranch
        case .commission: .behindCommission
        case .department: .behindDepartment
        case .other: .behindOtherSpace
        }
    }
}
