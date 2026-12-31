//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// Asks everyone in a conversation to confirm that they've read an announcement.
///
/// It's a poll of its own below the announcement, with a single answer. So the announcement stays an ordinary message with its links and
/// files, people without our app can answer too, and our server needs nothing new. The older Element for iPhone doesn't show such a poll.
nonisolated enum ReadConfirmation {
    /// A message that asks for confirmations.
    struct Announcement: Hashable {
        /// `nil` right after it was sent. Then the poll is just below it, otherwise it has to say which message it's about.
        var eventID: String?
        /// `nil` for a file or a picture without words.
        var text: String?
    }
    
    static let answerID = "eu.cusens.read_confirmation.read"
    static let answers = [(id: answerID, text: "Am citit")]
    
    /// Whether a poll is such a request. The words count too, because they're what people with another app answer.
    static func isRequest(question: String, answers: [(id: String, text: String)]) -> Bool {
        answers.elementsEqual(Self.answers, by: ==) && quote(in: question) != nil
    }
    
    /// The content of the poll for an announcement.
    static func request(for announcement: Announcement) throws -> String {
        try Content(poll: PollStart(question: question(about: announcement.text), answers: answers),
                    eventID: announcement.eventID).json
    }
}

// MARK: - Words

/// What goes into the conversation in words. Always in Romanian, whatever the language of this phone, because everybody in the
/// conversation reads the same message. Whoever changes these words has to go on reading the old ones too.
nonisolated extension ReadConfirmation {
    private static let questionWithoutQuote = "Confirmă că ai citit mesajul"
    private static let quoteStart = "Confirmă că ai citit: „"
    private static let quoteEnd = "”"
    private static let longestQuote = 80
    /// In bytes, because a single letter can have hundreds of accents.
    private static let longestQuestion = 2000
    /// Marks that could end the quote or look like it, with those that take their place.
    private static let quoteMarks: [Unicode.Scalar: Unicode.Scalar] = ["„": "«", "“": "«", "‟": "«", "”": "»"]
    
    /// Quotes the announcement, because the list of conversations shows only the newest message, and that's the poll.
    static func question(about text: String?) -> String {
        let scalars = (text ?? "").withoutMarkdown.unicodeScalars
            .filter { !$0.properties.isBidiControl }
            .map { quoteMarks[$0] ?? $0 }
        let quote = String(String.UnicodeScalarView(scalars))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        guard !quote.isEmpty else { return questionWithoutQuote }
        let question = quoteStart + (quote.count > longestQuote ? quote.shortened(to: longestQuote) + "…" : quote) + quoteEnd
        return question.utf8.count > longestQuestion ? questionWithoutQuote : question
    }
    
    /// The quote in one of our questions, empty if it has none. `nil` if the question says anything else, so that the button can't
    /// confirm more than what's quoted.
    static func quote(in question: String) -> String? {
        guard question != questionWithoutQuote else { return "" }
        guard question.utf8.count <= longestQuestion, question.hasPrefix(quoteStart), question.hasSuffix(quoteEnd) else { return nil }
        let quote = question.dropFirst(quoteStart.count).dropLast(quoteEnd.count)
        // Scalars, because an invisible one after a mark makes it a different letter.
        guard quote.count <= longestQuote + 1, !quote.contains(where: \.isNewline),
              !quote.unicodeScalars.contains(where: { quoteMarks[$0] != nil || $0.properties.isBidiControl }) else { return nil }
        return String(quote)
    }
}

private nonisolated extension String {
    /// "Ana" for "[Ana](https://matrix.to/…)", which is how a message names someone.
    var withoutMarkdown: String {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: self, options: options)).map { String($0.characters) } ?? self
    }
}

// MARK: - Writing

private nonisolated struct Content: Encodable {
    let poll: PollStart
    let text: String
    /// That of a notice for a poll right below its announcement, so that it doesn't notify everyone a second time.
    let messageType: String?
    /// Makes the poll an answer to the announcement, so that every app shows what it's about.
    let relation: [String: [String: String]]?
    
    init(poll: PollStart, eventID: String?) {
        self.poll = poll
        text = poll.inWords
        messageType = eventID == nil ? "m.notice" : nil
        relation = eventID.map { ["m.in_reply_to": ["event_id": $0]] }
    }
    
    enum CodingKeys: String, CodingKey {
        case poll = "org.matrix.msc3381.poll.start"
        case text = "org.matrix.msc1767.text"
        case messageType = "msgtype"
        case relation = "m.relates_to"
    }
}
