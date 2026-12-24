//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// Who holds which office in SENS, as our bot writes it down from Authentik.
///
/// It's one entry in the room "General", which only people in it can read. The app shows it only if our bot wrote it, so that
/// nobody can give an office to themselves or to others, whatever they may change in that room.
nonisolated struct RoleList: Decodable {
    struct Content: Decodable {
        /// By the person's ID: the names of their offices by language, the highest office first. Gone from an entry that was taken back.
        // The bot writes the Romanian name in every language, because offices are official titles.
        let people: [String: [[String: String]]]?
    }
    
    /// The bot writes the list at least every night, so one night may go wrong. After that nobody can know who left an office since.
    static let longestAge: TimeInterval = 50 * 60 * 60
    
    let sender: String
    let writtenAt: Double
    let content: Content
    
    private enum CodingKeys: String, CodingKey {
        case sender, content
        case writtenAt = "origin_server_ts"
    }
    
    /// The names of everyone's offices, by the person's ID.
    func roles(language: String, now: Date) -> [String: [String]] {
        guard sender == SENSConfiguration.rolesWriter, now.timeIntervalSince1970 - writtenAt / 1000 < Self.longestAge else { return [:] }
        return (content.people ?? [:]).compactMapValues { offices in
            let names = offices.compactMap { $0[language] ?? $0["en"] }
            return names.isEmpty ? nil : names
        }
    }
}

extension MemberRequests {
    /// The names of everyone's offices, by the person's ID. Empty for people who aren't in "General".
    func roles(language: String = .appLanguage, now: Date = .now) async throws -> [String: [String]] {
        do {
            let entry = try await generalRoom.appending(path: "state/eu.cusens.offices").appending(queryItems: [.init(name: "format", value: "event")])
            return try await JSONDecoder().decode(RoleList.self, from: send("GET", entry)).roles(language: language, now: now)
        } catch Failure.status(403), Failure.status(404) {
            MXLog.info("[SENS] No list of offices for this member")
            return [:]
        }
    }
    
    /// The address for questions about the room "General".
    var generalRoom: URL {
        get async throws {
            struct Room: Decodable { let room_id: String }
            
            let matrix = try homeserverURL.appending(path: "_matrix/client/v3")
            let room = try await JSONDecoder().decode(Room.self, from: send("GET", matrix.appending(path: "directory/room/\(SENSConfiguration.generalRoom)")))
            return matrix.appending(path: "rooms/\(room.room_id)")
        }
    }
}

private extension String {
    /// `ro` or `en`, also on phones set to English (US).
    static var appLanguage: String {
        String(Bundle.main.preferredLocalizations.first?.prefix(2) ?? "en")
    }
}
