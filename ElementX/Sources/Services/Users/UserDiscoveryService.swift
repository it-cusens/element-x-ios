//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

final class UserDiscoveryService: UserDiscoveryServiceProtocol {
    private let clientProxy: ClientProxyProtocol
    private let roles: Roles // SENS
    
    init(clientProxy: ClientProxyProtocol, roles: Roles = .shared) {
        self.clientProxy = clientProxy
        self.roles = roles
    }
    
    func searchProfiles(with searchQuery: String) async -> Result<[UserProfile], UserDiscoveryErrorType> {
        async let queriedProfile = profileIfPossible(with: searchQuery)
        async let officeHolders = roles.people(searchQuery: searchQuery) // SENS
        
        do {
            let searchedUsers = try await clientProxy.searchUsers(searchTerm: searchQuery, limit: 10).get()
            let users = await merge(queriedProfile: queriedProfile, officeHolders: officeHolders, searchResults: searchedUsers)
            return .success(filterAccountOwner(users))
        } catch {
            // we want to show the profile (if any) even if the search fails
            if let queriedProfile = await queriedProfile {
                return .success([queriedProfile])
            }
            // SENS: the offices don't need the search
            let officeHolders = await filterAccountOwner(officeHolders)
            return officeHolders.isEmpty ? .failure(.failedSearchingUsers) : .success(officeHolders)
        }
    }
    
    private func merge(queriedProfile: UserProfile?, officeHolders: [UserProfile], searchResults: SearchUsersResults) -> [UserProfile] {
        // SENS: people with an office come before those who only typed it into their name.
        let officeHolderIDs = Set(officeHolders.map(\.id))
        let searchResults = officeHolders + searchResults.results.filter { !officeHolderIDs.contains($0.id) }
        
        guard let queriedProfile else {
            return searchResults
        }
        
        let filteredSearchResult = searchResults.filter {
            $0.id != queriedProfile.id
        }
        
        return [queriedProfile] + filteredSearchResult
    }
    
    private func profileIfPossible(with searchQuery: String) async -> UserProfile? {
        guard searchQuery.isMatrixIdentifier, searchQuery != clientProxy.userID else {
            return nil
        }
        
        let getProfileResult = try? await clientProxy.profile(for: searchQuery).get()
        
        // fallback to a "local profile" if the profile api fails
        return getProfileResult ?? .init(userID: searchQuery)
    }
    
    private func filterAccountOwner(_ profiles: [UserProfile]) -> [UserProfile] {
        let accountOwnerID = clientProxy.userID
        return profiles.filter { $0.id != accountOwnerID }
    }
}

private extension String {
    var isMatrixIdentifier: Bool {
        MatrixEntityRegex.isMatrixUserIdentifier(self)
    }
}
