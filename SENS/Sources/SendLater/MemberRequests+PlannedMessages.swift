//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// Our server sends messages later with MSC4140, which its calls use too.
extension MemberRequests {
    /// How far ahead the server lets members plan, or `nil` if it doesn't send anything later.
    func longestDelay() async throws -> TimeInterval? {
        let url = try homeserverURL.appending(path: "_matrix/client/v3/capabilities")
        let milliseconds = try await JSONDecoder().decode(CapabilitiesAnswer.self, from: send("GET", url)).capabilities.delayedEvents?.maxDelay
        return milliseconds.flatMap { $0 > 0 ? $0 / 1000 : nil }
    }
    
    /// All messages that the member has planned, on any device. Encrypted ones come without their content.
    func plannedMessages() async throws -> [PlannedMessage] {
        let url = try delayedEventsURL.appending(path: "delayed_events")
        let deviceID = try client.deviceId()
        return try await JSONDecoder().decode(DelayedEventsAnswer.self, from: send("GET", url)).events.compactMap { $0.plannedMessage(deviceID: deviceID) }
    }
    
    func cancelPlannedMessage(_ id: String) async throws {
        try await send("POST", delayedEventsURL.appending(components: "delayed_events", id), body: ["action": "cancel"])
    }
    
    /// Whether a planned message whose time has passed is in its room.
    func hasArrived(_ message: PlannedMessage) async throws -> Bool {
        let filter = try JSONSerialization.data(withJSONObject: ["types": ["m.room.message", "m.room.encrypted"], "senders": [client.userId()]])
        let limit = 100
        let url = try homeserverURL.appending(path: "_matrix/client/v3/rooms").appending(components: message.roomID, "messages").appending(queryItems: [
            .init(name: "dir", value: "b"),
            .init(name: "limit", value: String(limit)),
            // In a URL the server reads "+" as a space, and names can have one.
            .init(name: "filter", value: String(decoding: filter, as: UTF8.self).replacing("+", with: #"\u002B"#))
        ])
        
        do {
            let events = try await JSONDecoder().decode(MessagesAnswer.self, from: send("GET", url)).chunk
            // Someone who has written this much since then gets no false warning: the message can be further back.
            let isFurtherBack = events.count >= limit && events.allSatisfy { $0.date > message.date }
            return isFurtherBack || events.contains { $0.unsigned?.plannedID == message.id }
        } catch Failure.status(403), Failure.status(404) {
            return false // The member has left the room.
        }
    }
    
    private var delayedEventsURL: URL {
        get throws { try homeserverURL.appending(path: "_matrix/client/unstable/org.matrix.msc4140") }
    }
}

// MARK: - Answers

private nonisolated struct CapabilitiesAnswer: Decodable {
    struct Capabilities: Decodable {
        struct DelayedEvents: Decodable {
            let maxDelay: Double
            
            enum CodingKeys: String, CodingKey {
                case maxDelay = "max_delay_ms"
            }
        }
        
        let delayedEvents: DelayedEvents?
        
        enum CodingKeys: String, CodingKey {
            case delayedEvents = "org.matrix.msc4140.delayed_events"
        }
    }
    
    let capabilities: Capabilities
}

private nonisolated struct DelayedEventsAnswer: Decodable {
    /// Calls put events of their own into this list.
    struct Event: Decodable {
        let id: String
        let roomID: String
        let type: String
        let delay: Double
        let start: Double
        let content: PlannedMessage.Content?
        let encryptedContent: EncryptedContent?
        
        struct EncryptedContent: Decodable {
            let deviceID: String?
            
            enum CodingKeys: String, CodingKey {
                case deviceID = "device_id"
            }
        }
        
        func plannedMessage(deviceID: String) -> PlannedMessage? {
            let date = Date(timeIntervalSince1970: (start + delay) / 1000).roundedToMinute
            switch type {
            case "m.room.message":
                return content.map { .init(id: id, roomID: roomID, date: date, content: $0) }
            case "m.room.encrypted" where PlannedMessage.isDelay(Int(delay)):
                return .init(id: id, roomID: roomID, date: date, isFromOtherDevice: encryptedContent?.deviceID != deviceID)
            default:
                return nil
            }
        }
        
        enum CodingKeys: String, CodingKey {
            case id = "delay_id", roomID = "room_id", type, delay = "delay_ms", start = "delayed_since_ts", content
        }
        
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            roomID = try container.decode(String.self, forKey: .roomID)
            type = try container.decode(String.self, forKey: .type)
            delay = try container.decode(Double.self, forKey: .delay)
            start = try container.decode(Double.self, forKey: .start)
            content = try? container.decode(PlannedMessage.Content.self, forKey: .content)
            encryptedContent = try? container.decode(EncryptedContent.self, forKey: .content)
        }
    }
    
    let events: [Event]
    
    enum CodingKeys: String, CodingKey {
        case events = "delayed_events"
    }
}

private nonisolated struct MessagesAnswer: Decodable {
    struct Event: Decodable {
        struct Unsigned: Decodable {
            /// Only the sender gets to see it.
            let plannedID: String?
            
            enum CodingKeys: String, CodingKey {
                case plannedID = "org.matrix.msc4140.delay_id"
            }
        }
        
        let timestamp: Double
        let unsigned: Unsigned?
        
        var date: Date {
            Date(timeIntervalSince1970: timestamp / 1000)
        }
        
        enum CodingKeys: String, CodingKey {
            case timestamp = "origin_server_ts", unsigned
        }
    }
    
    let chunk: [Event]
}
