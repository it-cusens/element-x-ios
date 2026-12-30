//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// Who has confirmed an announcement and who hasn't yet, for its author.
nonisolated struct Readers: Hashable {
    let confirmed: [String]
    let missing: [String]
    
    var all: [String] {
        confirmed + missing
    }
    
    var count: Int {
        confirmed.count + missing.count
    }
    
    /// - Parameters:
    ///   - userIDs: Everyone the announcement is for.
    ///   - confirmations: Whoever has confirmed, also if they've left the conversation since.
    init(_ userIDs: some Sequence<String>, confirmations: Set<String>) {
        var confirmed = [String](), missing = [String]()
        for userID in userIDs {
            if confirmations.contains(userID) {
                confirmed.append(userID)
            } else {
                missing.append(userID)
            }
        }
        self.confirmed = confirmed
        self.missing = missing
    }
}

/// The readers from one branch, or those without a branch of their own.
nonisolated struct BranchReaders: Identifiable, Hashable {
    enum Branch: Hashable {
        case named(String)
        case severalBranches
        case noBranch
    }
    
    let branch: Branch
    let readers: Readers
    
    var id: Branch {
        branch
    }
}

nonisolated extension Readers {
    /// The same people by branch, in the order of the alphabet and with those who aren't in exactly one branch at the end.
    /// Empty if there's only one group, because then it says nothing.
    /// - Parameter branches: The people in each branch, by the name of its space.
    func byBranch(_ branches: [String: [String]]) -> [BranchReaders] {
        // Those who lead the whole party can be in the spaces of many branches.
        let branchOfPerson = Dictionary(branches.flatMap { name, userIDs in
            userIDs.map { ($0, BranchReaders.Branch.named(name.withoutBranchWord)) }
        }) { _, _ in .severalBranches }
        let confirmations = Set(confirmed)
        let groups = Dictionary(grouping: all) { branchOfPerson[$0] ?? .noBranch }
        guard groups.count > 1 else { return [] }
        
        return groups
            .map { BranchReaders(branch: $0, readers: Readers($1, confirmations: confirmations)) }
            .sorted { $0.branch < $1.branch }
    }
}

nonisolated extension BranchReaders.Branch: Comparable {
    static func < (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.named(let lhs), .named(let rhs)): lhs.localizedStandardCompare(rhs) == .orderedAscending
        case (.named, _): true
        case (.severalBranches, .noBranch): true
        default: false
        }
    }
}
