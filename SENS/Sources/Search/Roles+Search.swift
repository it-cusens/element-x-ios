//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

extension Roles {
    /// Whether a search is for one of a person's offices, for example "copresedinte prahova" or "maria cluj".
    func find(_ userID: String, name: String?, searchQuery: String) -> Bool {
        let offices = of(userID)
        guard !offices.isEmpty else { return false }
        let search = SearchWords(searchQuery)
        return offices.contains { search.find($0.searchText, name: name ?? "") }
    }
    
    /// The office that a search finds someone by, otherwise the highest one.
    func office(of userID: String, name: String?, searchQuery: String) -> String? {
        let search = SearchWords(searchQuery)
        let offices = of(userID)
        return offices.first { search.find($0.searchText, name: name ?? "") } ?? offices.first
    }
    
    /// The people that a search finds by their office, the highest offices first.
    func people(searchQuery: String) async -> [UserProfile] {
        let search = SearchWords(searchQuery)
        guard byPerson.values.contains(where: { $0.contains { search.touch($0.searchText) } }) else { return [] }
        
        let profiles = await profiles.load(with: requests)
        let people = byPerson.compactMap { userID, offices -> FoundPerson? in
            guard let profile = profiles[userID] else { return nil }
            return offices
                .filter { search.find($0.searchText, name: profile.displayName ?? "") }
                .map { FoundPerson(profile: profile, office: $0, search: search) }
                .min()
        }
        return people.sorted().map(\.profile)
    }
}

private nonisolated struct FoundPerson: Comparable {
    /// The first words of the offices, the highest one first. The list has an order only for the offices of one person.
    private static let order = ["Președinte", "Copreședinte", "Vicepreședinte", "Secretar", "Consiliul", "Coordonare", "Comitetul", "Comisia"]
    
    let profile: UserProfile
    private let office: String
    private let isWholeOffice: Bool
    private let rank: Int
    
    init(profile: UserProfile, office: String, search: SearchWords) {
        self.profile = profile
        self.office = office
        isWholeOffice = search.areAll(of: office)
        rank = Self.order.firstIndex { office.hasPrefix($0) } ?? Self.order.count
    }
    
    static func < (lhs: Self, rhs: Self) -> Bool {
        // "vicepreședinte" is first of all the one of the whole party, who has no branch behind the office.
        if lhs.isWholeOffice != rhs.isWholeOffice { return lhs.isWholeOffice }
        if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
        if lhs.office != rhs.office { return lhs.office.localizedStandardCompare(rhs.office) == .orderedAscending }
        return (lhs.profile.displayName ?? "").localizedStandardCompare(rhs.profile.displayName ?? "") == .orderedAscending
    }
}

private nonisolated extension String {
    /// An office that names no branch or department is a national one.
    var searchText: String {
        contains("·") || contains("(") ? self : "\(self) național"
    }
}
