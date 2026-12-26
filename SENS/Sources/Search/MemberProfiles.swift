//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// The names and pictures of people with an office, because the list of offices has only their IDs.
///
/// They're asked for when someone searches for an office, and stay in memory. After an hour, the next search gets new ones.
final class MemberProfiles {
    private static let longestAge: TimeInterval = 60 * 60
    private static let retryInterval: TimeInterval = 60
    
    /// Asks the server at the moment.
    private(set) var loading: Task<Void, Never>?
    
    private var byID: [String: UserProfile] = [:]
    private var nextUpdate = Date.distantPast
    
    /// The profiles of these people, by ID. Waits for the server only the first time, and leaves out those that it doesn't have.
    func load(for userIDs: Set<String>, with requests: MemberRequests?, now: Date = .now) async -> [String: UserProfile] {
        guard let requests, now >= nextUpdate else { return byID }
        
        // Every letter that the member types comes here, so all of them wait for the same answer.
        if loading == nil {
            loading = Task { await update(for: userIDs, with: requests, now: now) }
        }
        if byID.isEmpty { await loading?.value }
        return byID
    }
    
    func keep(_ profiles: [String: UserProfile], until nextUpdate: Date = .now.addingTimeInterval(longestAge)) {
        byID = profiles
        self.nextUpdate = nextUpdate
    }
    
    func forget() {
        loading?.cancel()
        loading = nil
        keep([:], until: .distantPast)
    }
    
    // MARK: - Private
    
    private func update(for userIDs: Set<String>, with requests: MemberRequests, now: Date) async {
        do {
            let profiles = try await requests.profilesInGeneral()
            guard !Task.isCancelled else { return } // The answer is for the account or the offices before.
            keep(profiles.filter { userIDs.contains($0.key) }, until: now.addingTimeInterval(Self.longestAge))
        } catch {
            guard !Task.isCancelled else { return }
            MXLog.warning("[SENS] Couldn't load the names of people with an office: \(error)")
            nextUpdate = now.addingTimeInterval(Self.retryInterval)
        }
        loading = nil
    }
}

extension MemberRequests {
    /// The names and pictures of everyone in "General", by ID.
    func profilesInGeneral() async throws -> [String: UserProfile] {
        struct Members: Decodable {
            struct Member: Decodable {
                let display_name: String?
                let avatar_url: String?
            }
            
            let joined: [String: Member]
        }
        
        let members = try await JSONDecoder().decode(Members.self, from: send("GET", generalRoom.appending(path: "joined_members")))
        return Dictionary(uniqueKeysWithValues: members.joined.map { id, member in
            // Without any name, the app would warn that the account may not exist.
            (id, UserProfile(userID: id, displayName: member.display_name ?? ShortAddress.of(id), avatarURL: member.avatar_url.flatMap(URL.init(string:))))
        })
    }
}
