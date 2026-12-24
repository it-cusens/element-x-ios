//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// A meeting that members answer with "I'm coming" or "I can't".
///
/// In the conversation it's a poll with these two answers, with the details in a field of our own beside it. So people without our
/// app read the same in words and can answer too, and our server needs nothing new.
nonisolated struct EventCard: Hashable {
    enum Answer: String, CaseIterable {
        case coming = "eu.cusens.event.coming"
        case notComing = "eu.cusens.event.not_coming"
    }
    
    static let longestTitle = 120
    static let longestPlace = 250
    static let longestNote = 1000
    
    var title: String
    var start: Date
    var end: Date?
    /// The time zone of whoever made the card.
    var timeZone: TimeZone
    var place = ""
    /// Where to join online. A meeting can have a place too.
    var link: URL?
    var note = ""
    var isCancelled = false
    
    /// Until when members can answer. A meeting without an end counts as over after three hours.
    var closingDate: Date {
        end ?? start.addingTimeInterval(3 * 60 * 60)
    }
    
    var isClosed: Bool {
        isCancelled || closingDate < .now
    }
    
    /// The link as long as it's of use: meetings run late, and whoever drops out wants to come back.
    var linkToJoin: URL? {
        isCancelled || closingDate.addingTimeInterval(3 * 60 * 60) < .now ? nil : link
    }
}

/// Who has answered an event, and how.
nonisolated struct EventAnswers: Hashable {
    let coming: [String]
    let notComing: [String]
    
    var isEmpty: Bool {
        coming.isEmpty && notComing.isEmpty
    }
    
    /// - Parameter votes: The users who chose each answer of the poll.
    init(votes: [String: [String]]) {
        coming = votes[EventCard.Answer.coming.rawValue] ?? []
        notComing = votes[EventCard.Answer.notComing.rawValue] ?? []
    }
    
    subscript(_ answer: EventCard.Answer) -> [String] {
        switch answer {
        case .coming: coming
        case .notComing: notComing
        }
    }
    
    /// For example "Ana, Dan, Eva and 3 more".
    static func shortList(of names: [String]) -> String {
        let list = names.prefix(3).joined(separator: ", ")
        return names.count > 3 ? String(format: EventTexts["event_and_more"], list, names.count - 3) : list
    }
}

// MARK: - Reading

nonisolated extension EventCard {
    /// Whether a poll with these answers can be an event. The words count too, because they're what people with another app choose.
    static func isEvent(answers: [(id: String, text: String)]) -> Bool {
        answers.elementsEqual(Answer.allCases.map { ($0.rawValue, $0.words) }, by: ==)
    }
    
    /// Reads the card out of a poll. There's none if the poll says something else in words, or if another app changed it last,
    /// because then the details are the old ones.
    /// - Parameters:
    ///   - question: What the poll says in words.
    ///   - originalJSON: The poll as it was sent.
    ///   - latestEditJSON: The last change to it, if there is one.
    init?(question: String, originalJSON: String?, latestEditJSON: String?) {
        let decoder = JSONDecoder()
        let details = if let latestEditJSON {
            try? decoder.decode(Message.self, from: Data(latestEditJSON.utf8)).content.newContent?.details
        } else {
            try? originalJSON.map { try decoder.decode(Message.self, from: Data($0.utf8)) }?.content.details
        }
        guard let details, let card = EventCard(details), card.isSaid(by: question) else { return nil }
        self = card
    }
    
    /// Anyone in the conversation can write anything into these fields, so what doesn't make sense is left out.
    private init?(_ details: Details) {
        let title = details.title.shortened(to: Self.longestTitle)
        guard !title.isEmpty, let start = Self.date(details.start) else { return nil }
        self.init(title: title,
                  start: start,
                  end: details.end.flatMap(Self.date).flatMap { $0 > start ? $0 : nil },
                  timeZone: details.timeZone.flatMap { TimeZone(identifier: $0) } ?? .romania,
                  place: details.place?.shortened(to: Self.longestPlace) ?? "",
                  link: details.link.flatMap(MeetingLink.read),
                  note: details.note?.shortened(to: Self.longestNote) ?? "",
                  isCancelled: details.isCancelled ?? false)
    }
    
    private static func date(_ milliseconds: Int64) -> Date? {
        let endOf2199: Int64 = 7_258_118_400_000
        guard (0..<endOf2199).contains(milliseconds) else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1000)
    }
}

// MARK: - Writing

nonisolated extension EventCard {
    /// The poll that shows this card.
    var content: String {
        get throws { try PollContent(self).json }
    }
    
    /// The change that puts this card in the place of an earlier one. The answers keep their IDs, so nobody has to answer again.
    func content(replacing eventID: String) throws -> String {
        try PollReplacement(content: .init(self), relation: .init(eventID: eventID)).json
    }
}

/// The parts of a poll (MSC3381) that we write, with our field beside them.
private nonisolated struct PollContent: Encodable {
    struct Text: Encodable {
        let text: String
        
        enum CodingKeys: String, CodingKey {
            case text = "org.matrix.msc1767.text"
        }
    }
    
    struct Answer: Encodable {
        let id: String
        let text: String
        
        enum CodingKeys: String, CodingKey {
            case id
            case text = "org.matrix.msc1767.text"
        }
    }
    
    struct Poll: Encodable {
        let question: Text
        let kind = "org.matrix.msc3381.poll.disclosed"
        let maxSelections = 1
        let answers: [Answer]
        
        enum CodingKeys: String, CodingKey {
            case question, kind, answers
            case maxSelections = "max_selections"
        }
    }
    
    let poll: Poll
    let details: Details
    /// For apps that don't know polls.
    let text: String
    
    init(_ card: EventCard) {
        let answers = EventCard.Answer.allCases.map { Answer(id: $0.rawValue, text: $0.words) }
        poll = Poll(question: .init(text: card.words), answers: answers)
        details = Details(card)
        text = ([card.words] + answers.enumerated().map { "\($0.offset + 1). \($0.element.text)" }).joined(separator: "\n")
    }
    
    enum CodingKeys: String, CodingKey {
        case poll = "org.matrix.msc3381.poll.start"
        case details = "eu.cusens.event"
        case text = "org.matrix.msc1767.text"
    }
}

/// A poll that takes the place of an earlier one.
private nonisolated struct PollReplacement: Encodable {
    struct Relation: Encodable {
        let type = "m.replace"
        let eventID: String
        
        enum CodingKeys: String, CodingKey {
            case type = "rel_type"
            case eventID = "event_id"
        }
    }
    
    let content: PollContent
    let relation: Relation
    
    enum CodingKeys: String, CodingKey {
        case content = "m.new_content"
        case relation = "m.relates_to"
    }
    
    /// Apps that don't know changes read the new content as a poll of its own.
    func encode(to encoder: Encoder) throws {
        try content.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(content, forKey: .content)
        try container.encode(relation, forKey: .relation)
    }
}

private nonisolated extension Encodable {
    var json: String {
        get throws { try String(decoding: JSONEncoder().encode(self), as: UTF8.self) }
    }
}

// MARK: - Our field

/// What's in our field of the poll. The times are in milliseconds, as everywhere in Matrix.
private nonisolated struct Details: Codable {
    let title: String
    let start: Int64
    let end: Int64?
    let timeZone: String?
    let place: String?
    let link: String?
    let note: String?
    let isCancelled: Bool?
    
    init(_ card: EventCard) {
        title = card.title
        start = card.start.milliseconds
        end = card.end?.milliseconds
        timeZone = card.timeZone.identifier
        place = card.place.isEmpty ? nil : card.place
        link = card.link?.absoluteString
        note = card.note.isEmpty ? nil : card.note
        isCancelled = card.isCancelled ? true : nil
    }
    
    enum CodingKeys: String, CodingKey {
        case title, start, end, place, link, note
        case timeZone = "time_zone"
        case isCancelled = "cancelled"
    }
}

/// The parts of a message that we read.
private nonisolated struct Message: Decodable {
    struct Content: Decodable {
        let details: Details?
        let newContent: NewContent?
        
        enum CodingKeys: String, CodingKey {
            case details = "eu.cusens.event"
            case newContent = "m.new_content"
        }
    }
    
    struct NewContent: Decodable {
        let details: Details?
        
        enum CodingKeys: String, CodingKey {
            case details = "eu.cusens.event"
        }
    }
    
    let content: Content
}

private nonisolated extension Date {
    var milliseconds: Int64 {
        Int64((timeIntervalSince1970 * 1000).rounded())
    }
}

nonisolated extension String {
    /// Without spaces around it, and cut off where it gets too long for a card.
    func shortened(to length: Int) -> String {
        String(trimmingCharacters(in: .whitespacesAndNewlines).prefix(length))
    }
}

nonisolated extension TimeZone {
    static let romania = TimeZone(identifier: "Europe/Bucharest") ?? .gmt
}
