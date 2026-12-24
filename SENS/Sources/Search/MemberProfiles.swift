//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// The names and pictures of the people in "General", because the list of offices has only their IDs.
///
/// They're asked for when someone searches for an office, and stay in memory for an hour.
final class MemberProfiles {
    private static let longestAge: TimeInterval = 60 * 60
    
    private var byID: [String: UserProfile] = [:]
    private var loadedAt = Date.distantPast
    private var loading: Task<[String: UserProfile], Error>?
    
    /// The profiles by the person's ID, or those from before if the server doesn't answer.
    func load(with requests: MemberRequests?, now: Date = .now) async -> [String: UserProfile] {
        guard let requests, now.timeIntervalSince(loadedAt) >= Self.longestAge else { return byID }
        
        // Every letter that the member types asks for the profiles, so all of them wait for the same answer.
        let task = loading ?? Task { try await requests.profilesInGeneral() }
        loading = task
        let result = await task.result
        guard loading == task else { return byID } // Another search was faster, or the answer is for the account before.
        
        loading = nil
        switch result {
        case .success(let profiles): keep(profiles, now: now)
        case .failure(let error): MXLog.warning("[SENS] Couldn't load the names of people with an office: \(error)")
        }
        return byID
    }
    
    func keep(_ profiles: [String: UserProfile], now: Date = .now) {
        byID = profiles
        loadedAt = now
    }
    
    func forget() {
        loading?.cancel()
        loading = nil
        keep([:], now: .distantPast)
    }
}

extension MemberRequests {
    /// The names and pictures of the people in "General", by ID.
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
