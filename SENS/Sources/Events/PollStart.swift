//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// A poll as we send it (MSC3381), with answers that keep the same IDs in all conversations.
nonisolated struct PollStart: Encodable {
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
    
    let question: Text
    let kind = "org.matrix.msc3381.poll.disclosed"
    let maxSelections = 1
    let answers: [Answer]
    
    /// For apps that don't know polls.
    var inWords: String {
        ([question.text] + answers.enumerated().map { "\($0.offset + 1). \($0.element.text)" }).joined(separator: "\n")
    }
    
    init(question: String, answers: [(id: String, text: String)]) {
        self.question = .init(text: question)
        self.answers = answers.map { Answer(id: $0.id, text: $0.text) }
    }
    
    enum CodingKeys: String, CodingKey {
        case question, kind, answers
        case maxSelections = "max_selections"
    }
}

nonisolated extension Encodable {
    var json: String {
        get throws { try String(decoding: JSONEncoder().encode(self), as: UTF8.self) }
    }
}
