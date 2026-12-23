//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// The people in a list whose names look the same. Only they get their short address as well, everyone else is just a name.
nonisolated struct SameNames {
    private let ids: Set<String>
    
    init(_ users: [UserProfile]) {
        self.init(users.map { ($0.id, $0.displayName) })
    }
    
    init(_ members: [RoomMemberDetails]) {
        self.init(members.map { ($0.id, $0.name) })
    }
    
    private init(_ people: [(id: String, name: String?)]) {
        let idsByName = people.reduce(into: [String: Set<String>]()) { result, person in
            result[Self.simplified(person.name ?? ShortAddress.of(person.id)), default: []].insert(person.id)
        }
        ids = idsByName.values.reduce(into: []) { result, ids in
            if ids.count > 1 {
                result.formUnion(ids)
            }
        }
    }
    
    /// The line under the name: `maria.pop` for someone who shares their name, the full address for a stranger, otherwise nothing.
    func details(for user: UserProfile) -> String? {
        details(id: user.id, name: user.displayName)
    }
    
    func details(for member: RoomMemberDetails) -> String? {
        details(id: member.id, name: member.name)
    }
    
    /// The name, or `maria.pop` for someone who shares it. For places with room for one short line.
    func title(for user: UserProfile) -> String {
        title(id: user.id, name: user.displayName)
    }
    
    func title(for member: RoomMemberDetails) -> String {
        title(id: member.id, name: member.name)
    }
    
    private func details(id: String, name: String?) -> String? {
        guard name != nil else { return nil } // The address already stands in for the name.
        let address = ShortAddress.of(id)
        return ids.contains(id) || address == id ? address : nil
    }
    
    private func title(id: String, name: String?) -> String {
        guard let name, !ids.contains(id) else { return ShortAddress.of(id) }
        return name
    }
    
    /// People type their names with and without capitals, diacritics and double spaces.
    private static func simplified(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
