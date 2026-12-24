//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// Sends event cards, and changes or cancels them.
///
/// Cancelling changes the card too, and doesn't end the poll: Element on a computer would show that as a result, with "I'm coming"
/// as the winner.
final class EventCards {
    enum Failure: Error {
        case noRoom
    }
    
    private let client: ClientProtocol?
    
    /// - Parameter client: The signed-in member. Without one, as in previews, nothing is sent.
    init(client: ClientProtocol?) {
        self.client = client
    }
    
    func send(_ card: EventCard, roomID: String) async throws {
        try await send("org.matrix.msc3381.poll.start", content: card.content, roomID: roomID)
        
        guard let link = card.linkInWords else { return }
        do {
            try await send(Notice(body: link), roomID: roomID)
        } catch {
            // The card is there, and trying again would send it twice.
            MXLog.error("[SENS] Can't send the link of the event: \(error)")
        }
    }
    
    /// Changes a card, and tells the others if that matters to them. If only one of the two works, it can simply be done again.
    /// - Parameters:
    ///   - eventID: The message with the card.
    ///   - old: The card so far.
    ///   - new: The card from now on.
    ///   - userIDs: Those who said that they're coming. They're mentioned, so that they hear about it in quiet rooms too.
    ///   - roomID: The conversation with the card.
    func change(_ eventID: String, from old: EventCard, to new: EventCard, mentioning userIDs: [String], roomID: String) async throws {
        try await send("org.matrix.msc3381.poll.start", content: new.content(replacing: eventID), roomID: roomID)
        
        guard let news = new.news(comparedTo: old) else { return }
        try await send(Reply(text: news, eventID: eventID, userIDs: userIDs), roomID: roomID)
    }
    
    private func send(_ message: some Encodable, roomID: String) async throws {
        try await send("m.room.message", content: String(decoding: JSONEncoder().encode(message), as: UTF8.self), roomID: roomID)
    }
    
    private func send(_ type: String, content: String, roomID: String) async throws {
        guard let room = try client?.getRoom(roomId: roomID) else { throw Failure.noRoom }
        // The member waits for the answer, so don't try for minutes.
        _ = try await room.sendRaw(eventType: type, content: content, requestConfigOverride: .init(retryLimit: 1, timeout: 20000))
    }
}

/// A message that notifies nobody.
private nonisolated struct Notice: Encodable {
    let type = "m.notice"
    let body: String
    
    enum CodingKeys: String, CodingKey {
        case body
        case type = "msgtype"
    }
}

/// An ordinary message that answers the card.
private nonisolated struct Reply: Encodable {
    struct Mentions: Encodable {
        let userIDs: [String]
        
        enum CodingKeys: String, CodingKey {
            case userIDs = "user_ids"
        }
    }
    
    struct Relation: Encodable {
        struct InReplyTo: Encodable {
            let eventID: String
            
            enum CodingKeys: String, CodingKey {
                case eventID = "event_id"
            }
        }
        
        let inReplyTo: InReplyTo
        
        enum CodingKeys: String, CodingKey {
            case inReplyTo = "m.in_reply_to"
        }
    }
    
    let type = "m.text"
    let body: String
    let mentions: Mentions
    let relation: Relation
    
    init(text: String, eventID: String, userIDs: [String]) {
        body = text
        mentions = .init(userIDs: userIDs)
        relation = .init(inReplyTo: .init(eventID: eventID))
    }
    
    enum CodingKeys: String, CodingKey {
        case body
        case type = "msgtype"
        case mentions = "m.mentions"
        case relation = "m.relates_to"
    }
}
