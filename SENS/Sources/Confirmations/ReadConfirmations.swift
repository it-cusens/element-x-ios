//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// Sends requests to confirm an announcement, and asks our server for the branches of those who should.
final class ReadConfirmations {
    enum Failure: Error {
        case noRoom
        /// The announcement is in the conversation, but the request isn't.
        case onlyAnnounced
    }
    
    private let client: ClientProtocol?
    private let urlSession: URLSession
    
    /// - Parameters:
    ///   - client: The signed-in member. Without one, as in previews, nothing is sent.
    ///   - urlSession: For questions to our own server.
    init(client: ClientProtocol?, urlSession: URLSession = .shared) {
        self.client = client
        self.urlSession = urlSession
    }
    
    /// Sends an announcement with the request below it.
    func announce(_ content: PlannedMessage.Content, roomID: String) async throws {
        try await send("m.room.message", content: content.json, roomID: roomID)
        do {
            try await ask(about: .init(text: content.body), roomID: roomID)
        } catch {
            MXLog.error("[SENS] Can't ask for confirmations: \(error)")
            throw Failure.onlyAnnounced
        }
    }
    
    /// Sends a request for an announcement that is in the conversation already.
    func ask(about announcement: ReadConfirmation.Announcement, roomID: String) async throws {
        try await send("org.matrix.msc3381.poll.start", content: ReadConfirmation.request(for: announcement), roomID: roomID)
    }
    
    /// The members of each branch who are in a conversation. Empty if the server doesn't say, for example because it has no such address.
    func branches(roomID: String) async -> [String: [String]] {
        do {
            return try await requests?.branches(roomID: roomID) ?? [:]
        } catch {
            MXLog.warning("[SENS] Can't load who is in which branch: \(error)")
            return [:]
        }
    }
    
    /// Everyone who has confirmed an announcement in a room without encryption. `nil` if the server can't be reached.
    func confirmations(of requestID: String, roomID: String) async -> Set<String>? {
        do {
            return try await requests?.confirmations(of: requestID, roomID: roomID)
        } catch {
            MXLog.warning("[SENS] Can't load who has confirmed: \(error)")
            return nil
        }
    }
    
    private var requests: MemberRequests? {
        client.map { MemberRequests(client: $0, keyServiceURL: SENSConfiguration.keyServiceURL, urlSession: urlSession) }
    }
    
    private func send(_ type: String, content: String, roomID: String) async throws {
        guard let room = try client?.getRoom(roomId: roomID) else { throw Failure.noRoom }
        // The member waits for the answer, so don't try for minutes.
        _ = try await room.sendRaw(eventType: type, content: content, requestConfigOverride: .init(retryLimit: 1, timeout: 20000))
    }
}

extension MemberRequests {
    /// The members of each branch who are in a conversation, by the name of the branch's space. The server only tells those who may write
    /// in "Anunțuri" there (`room_branches.py` in the Infrastructure repository).
    func branches(roomID: String) async throws -> [String: [String]] {
        struct Answer: Decodable { let branches: [String: [String]] }
        
        let url = try homeserverURL.appending(path: "_synapse/client/eu.cusens/room_branches").appending(queryItems: [.init(name: "room_id", value: roomID)])
        return try await JSONDecoder().decode(Answer.self, from: send("GET", url)).branches
    }
    
    /// Everyone whose last answer confirms an announcement. The server can't read the answers in encrypted rooms and leaves them out.
    func confirmations(of requestID: String, roomID: String) async throws -> Set<String> {
        let answerType = "org.matrix.msc3381.poll.response"
        let url = try homeserverURL.appending(path: "_matrix/client/v1/rooms/\(roomID)/relations/\(requestID)/m.reference/\(answerType)")
        var hasConfirmed: [String: Bool] = [:]
        var nextPage: String?
        repeat {
            let query = [URLQueryItem(name: "limit", value: "500")] + (nextPage.map { [URLQueryItem(name: "from", value: $0)] } ?? [])
            let answer = try await JSONSerialization.jsonObject(with: send("GET", url.appending(queryItems: query))) as? [String: Any]
            guard let answer, let events = answer["chunk"] as? [[String: Any]] else { throw Failure.unexpectedAnswer }
            // The newest one comes first.
            for event in events {
                guard let userID = event["sender"] as? String, hasConfirmed[userID] == nil,
                      let answers = ((event["content"] as? [String: Any])?[answerType] as? [String: Any])?["answers"] as? [String] else { continue }
                hasConfirmed[userID] = answers.contains(ReadConfirmation.answerID)
            }
            nextPage = answer["next_batch"] as? String
        } while nextPage != nil
        return Set(hasConfirmed.filter(\.value).keys)
    }
}
