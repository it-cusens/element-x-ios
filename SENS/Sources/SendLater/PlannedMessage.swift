//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// A message that our server sends into a room at a set time, also while the phone is off.
nonisolated struct PlannedMessage: Codable, Equatable, Identifiable {
    /// The message as it arrives in the room.
    struct Content: Codable, Equatable {
        struct Mentions: Codable, Equatable {
            var userIDs: [String]?
            var room: Bool?
            
            enum CodingKeys: String, CodingKey {
                case userIDs = "user_ids", room
            }
        }
        
        var type = "m.text"
        var body: String
        var format: String?
        var formattedBody: String?
        var mentions: Mentions?
        
        enum CodingKeys: String, CodingKey {
            case type = "msgtype", body, format, formattedBody = "formatted_body", mentions = "m.mentions"
        }
    }
    
    /// The server's name for it. The message gets an event ID only when it arrives.
    let id: String
    let roomID: String
    /// When it arrives, in whole minutes.
    let date: Date
    /// `nil` if the message is encrypted and this phone doesn't have its text, because another device planned it.
    var content: Content?
    /// Whether an encrypted message comes from another device of the member. The server doesn't say it for others.
    var isFromOtherDevice = false
    /// The time has passed and the message isn't in the room, for example because the member may no longer write there.
    var wasNotSent = false
}

nonisolated extension PlannedMessage {
    /// Calls plan encrypted events too, to end them for a phone that loses its connection. Theirs wait for whole seconds, and ours
    /// never do, so that all of the member's devices can tell them apart.
    static func delay(until date: Date) -> Int {
        Int(max(0, date.timeIntervalSinceNow) * 1000) | 1
    }
    
    /// Whether an encrypted event that waits for this many milliseconds is a message.
    static func isDelay(_ milliseconds: Int) -> Bool {
        !milliseconds.isMultiple(of: 2)
    }
}

/// What this phone remembers of an account's planned messages. Element's settings go into the phone's backups and the texts of
/// messages don't, so it's a file beside the library's own data.
nonisolated struct PlannedMessagesFile {
    private let url: URL
    
    init(userID: String, folder: URL = .applicationSupportBaseDirectory) {
        let name = userID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? userID
        url = folder.appending(component: "planned-messages-\(name).json")
    }
    
    func read() -> [PlannedMessage] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([PlannedMessage].self, from: data)) ?? []
    }
    
    func write(_ messages: [PlannedMessage]) throws {
        guard !messages.isEmpty else { return delete() }
        try JSONEncoder().encode(messages).write(to: url, options: .atomic)
    }
    
    func delete() {
        try? FileManager.default.removeItem(at: url)
    }
}

nonisolated extension Date {
    /// The server counts from the moment it gets a message, so its times are a little off those that members choose.
    var roundedToMinute: Date {
        Date(timeIntervalSince1970: (timeIntervalSince1970 / 60).rounded() * 60)
    }
}
