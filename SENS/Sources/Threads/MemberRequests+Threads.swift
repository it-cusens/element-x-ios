//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

extension MemberRequests {
    /// All threads with unread replies, and the server's time when it answered.
    ///
    /// Never add `since` to this request: the server would delete the encryption keys that wait for this phone, because it
    /// takes them as received.
    func unreadThreads() async throws -> (MemberThreads.UnreadThreads, Date) {
        let nothing = ["types": [String]()]
        // With `lazy_load_members` the server doesn't have to go through all members of each room.
        let noState: [String: Any] = ["types": [String](), "lazy_load_members": true, "include_redundant_members": true]
        let filter: [String: Any] = ["presence": nothing,
                                     "account_data": nothing,
                                     "room": ["account_data": nothing,
                                              "ephemeral": nothing,
                                              "state": noState,
                                              "timeline": ["limit": 1, "types": [String](), "unread_thread_notifications": true]]]
        let url = try homeserverURL.appending(path: "_matrix/client/v3/sync").appending(queryItems: [
            .init(name: "filter", value: String(decoding: JSONSerialization.data(withJSONObject: filter), as: UTF8.self)),
            .init(name: "full_state", value: "true"), // Without it, rooms without anything to show are missing.
            .init(name: "set_presence", value: "offline"),
            // The server answers at once, but gives the same answer for two minutes when it gets the same request.
            .init(name: "timeout", value: String(Int.random(in: 0..<30000)))
        ])
        
        let (data, response) = try await answer(to: "GET", url)
        return try (JSONDecoder().decode(UnreadAnswer.self, from: data).unreadThreads, response.date ?? .now)
    }
    
    /// The thread that a message started, or `nil` if it has no replies.
    func thread(_ threadRootEventID: String, roomID: String) async throws -> ThreadOnServer? {
        let url = try roomURL(roomID).appending(components: "event", threadRootEventID)
        return try await JSONDecoder().decode(ThreadRoot.self, from: send("GET", url)).thread
    }
    
    /// Some of the threads in a room, those with the newest replies first.
    /// - Parameter page: What the last answer gave as its next page, or `nil` to begin.
    func threads(roomID: String, page: String?) async throws -> ThreadsOnServer {
        var queryItems = [URLQueryItem(name: "limit", value: "20")]
        if let page {
            queryItems.append(.init(name: "from", value: page))
        }
        let url = try homeserverURL.appending(path: "_matrix/client/v1/rooms").appending(components: roomID, "threads").appending(queryItems: queryItems)
        return try await JSONDecoder().decode(ThreadsAnswer.self, from: send("GET", url)).threads
    }
    
    func sendReadReceipt(for eventID: String, threadRootEventID: String, roomID: String, isPrivate: Bool) async throws {
        let url = try roomURL(roomID).appending(components: "receipt", isPrivate ? "m.read.private" : "m.read", eventID)
        try await send("POST", url, body: ["thread_id": threadRootEventID])
    }
    
    /// IDs of older rooms and messages can contain a slash, so they are added as components.
    private func roomURL(_ roomID: String) throws -> URL {
        try homeserverURL.appending(path: "_matrix/client/v3/rooms").appending(component: roomID)
    }
}

/// What the server knows about a thread.
struct ThreadOnServer: Equatable {
    struct LatestReply: Equatable {
        let eventID: String
        let senderID: String
        let date: Date
        /// `nil` for anything but a readable message, for example in an encrypted room.
        var body: String?
    }
    
    let numberOfReplies: Int
    var latestReply: LatestReply
}

/// Some of the threads in a room.
struct ThreadsOnServer {
    /// By the ID of the message that started the thread.
    let threads: [String: ThreadOnServer]
    /// `nil` when there are no more threads.
    let nextPage: String?
}

// MARK: - The server's answers

private struct UnreadAnswer: Decodable {
    struct Rooms: Decodable { let join: [String: Room]? }
    struct Room: Decodable { let unread_thread_notifications: [String: Count]? }
    struct Count: Decodable { let notification_count: UInt?, highlight_count: UInt? }
    
    let rooms: Rooms?
    
    var unreadThreads: MemberThreads.UnreadThreads {
        (rooms?.join ?? [:]).compactMapValues { room in
            let threads = (room.unread_thread_notifications ?? [:])
                .mapValues { MemberThreads.Unread(notifications: $0.notification_count ?? 0, mentions: $0.highlight_count ?? 0) }
                .filter { $0.value != .init() }
            return threads.isEmpty ? nil : threads
        }
    }
}

private struct ThreadsAnswer: Decodable {
    let chunk: [ThreadRoot]
    let next_batch: String?
    
    var threads: ThreadsOnServer {
        let threads = chunk.compactMap { root in root.thread.map { (root.event_id, $0) } }
        return .init(threads: Dictionary(threads) { $1 }, nextPage: next_batch)
    }
}

private struct ThreadRoot: Decodable {
    struct Unsigned: Decodable {
        let relations: Relations?
        private enum CodingKeys: String, CodingKey { case relations = "m.relations" }
    }
    
    struct Relations: Decodable {
        let thread: Thread?
        private enum CodingKeys: String, CodingKey { case thread = "m.thread" }
    }
    
    struct Thread: Decodable { let count: Int, latest_event: Event }
    struct Event: Decodable { let event_id: String, sender: String, origin_server_ts: Double, type: String, content: Content, unsigned: LatestUnsigned? }
    
    /// Other apps can send anything, so odd content mustn't make the whole answer unreadable.
    struct Content: Decodable {
        let body: String?
        private enum CodingKeys: String, CodingKey { case body }
        
        init(from decoder: Decoder) throws {
            body = try? decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .body)
        }
    }
    
    /// Holds the last change to a message, because the message itself keeps its first text.
    struct LatestUnsigned: Decodable {
        struct Relations: Decodable {
            let replacement: Replacement?
            private enum CodingKeys: String, CodingKey { case replacement = "m.replace" }
        }
        
        struct Replacement: Decodable { let content: NewContent }
        
        struct NewContent: Decodable {
            let content: Content?
            private enum CodingKeys: String, CodingKey { case content = "m.new_content" }
        }
        
        let relations: Relations?
        private enum CodingKeys: String, CodingKey { case relations = "m.relations" }
    }
    
    let event_id: String
    let unsigned: Unsigned?
    
    var thread: ThreadOnServer? {
        guard let thread = unsigned?.relations?.thread else { return nil }
        let reply = thread.latest_event
        let content = reply.unsigned?.relations?.replacement?.content.content ?? reply.content
        return .init(numberOfReplies: thread.count,
                     latestReply: .init(eventID: reply.event_id,
                                        senderID: reply.sender,
                                        date: Date(timeIntervalSince1970: (reply.origin_server_ts / 1000).rounded(.down)),
                                        body: reply.type == "m.room.message" ? content.body : nil))
    }
}

private extension HTTPURLResponse {
    /// The server's clock, because the phone's can be wrong.
    var date: Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return value(forHTTPHeaderField: "Date").flatMap(formatter.date)
    }
}
