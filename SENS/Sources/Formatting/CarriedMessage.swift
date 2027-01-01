//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import SwiftUI

/// A message on its way from the plain message box to the editor with formatting, and back.
///
/// That editor reads signs like `**`. It comes back empty for a text with `<`, a heading or a line of dashes, and gives a text fewer spaces and
/// empty lines. So it only keeps what it has read if there's formatting in it and nothing is missing. Otherwise it gets the text as it is.
struct CarriedMessage {
    /// The message with its signs, for the editor to read.
    let markdown: String
    /// The message as it is, sign by sign.
    let html: String
    
    private let words: String
    private let mentions: Set<String>
    
    init(_ message: NSAttributedString) {
        var markdown = ""
        var html = ""
        var words = ""
        var mentions: Set<String> = []
        message.enumerateAttributes(in: NSRange(location: 0, length: message.length)) { attributes, range, _ in
            if let link = attributes[.link], let id = (attributes[.MatrixUserID] ?? attributes[.MatrixRoomAlias]) as? String {
                // The address, as Element does it: a name may have signs in it that the editor reads.
                markdown += "[\(id)](\(link))"
                html += "<a href=\"\("\(link)".escapedForHTML)\">\(id.escapedForHTML)</a>"
                mentions.insert(id)
            } else {
                let text = if attributes[.MatrixAllUsersMention] != nil {
                    PillUtilities.atRoom
                } else if let link = attributes[.link], attributes[.attachment] != nil {
                    "\(link)" // A room or a message that has no name.
                } else {
                    message.attributedSubstring(from: range).string
                }
                markdown += text
                html += text.escapedForHTML
                words += text
            }
        }
        
        let lines = html.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        self.markdown = markdown
        self.html = lines.count == 1 ? html : lines.map { "<p>\($0.isEmpty ? "&nbsp;" : $0)</p>" }.joined()
        self.words = words
        self.mentions = mentions
    }
    
    /// Whether all words and mentions are in what the editor would send. Signs and the numbers of a list may be different there.
    func hasArrived(in sentText: String, mentioning sentMentions: [String]) -> Bool {
        guard mentions.isSubset(of: sentMentions) else { return false }
        guard !words.isBlank else { return true }
        // Mentions stand there with their address, in between the words.
        var arrived = sentText.lettersAndPictures[...]
        return !sentText.isBlank && words.lettersAndPictures.allSatisfy { character in
            guard let index = arrived.firstIndex(of: character) else { return false }
            arrived = arrived[(index + 1)...]
            return true
        }
    }
    
    /// Whether a message has more to it than lines and mentions of members and rooms.
    static func hasFormatting(html: String) -> Bool {
        html.replacingOccurrences(of: #"<br ?/?>|</?p>|<a href="https://matrix\.to/#/(@|%40|#|%23)[^"/?]*">[^<]*</a>"#, with: "", options: .regularExpression)
            .contains("<")
    }
    
    /// Whether everyone in the room is mentioned. The editor takes each "@room" for that, also the one in "contact@roomservice.ro".
    static func mentionsRoom(_ text: String) -> Bool {
        text.range(of: #"(?<![\p{L}\p{N}._+-])@room(?![\p{L}\p{N}])"#, options: .regularExpression) != nil
    }
    
    /// The place of the same words in the other editor's text, which may have other spaces and fewer signs. `nil` if that isn't clear.
    static func place(of range: NSRange, in text: String, carriedTo newText: String) -> NSRange? {
        let old = VisibleText(text)
        let new = VisibleText(newText)
        
        guard range.length > 0 else {
            guard old.units == new.units, range.location < (text as NSString).length else { return nil }
            guard let previous = old.positions.lastIndex(where: { $0 < range.location }) else { return NSRange(location: 0, length: 0) }
            let next = new.positions.dropFirst(previous + 1).first ?? (newText as NSString).length
            return NSRange(location: min(new.positions[previous] + range.location - old.positions[previous], next), length: 0)
        }
        
        let first = old.positions.firstIndex { $0 >= range.location } ?? old.positions.count
        let end = old.positions.firstIndex { $0 >= range.upperBound } ?? old.positions.count
        guard first < end else { return nil }
        
        let newFirst: Int
        if old.units == new.units {
            newFirst = first
        } else {
            let selected = Array(old.units[first..<end])
            let places = new.units.indices.dropLast(selected.count - 1).filter { Array(new.units[$0..<($0 + selected.count)]) == selected }
            guard places.count == 1 else { return nil }
            newFirst = places[0]
        }
        let location = new.positions[newFirst]
        return NSRange(location: location, length: new.positions[newFirst + end - first - 1] + 1 - location)
    }
}

/// What one can see of a text, and where it is.
private struct VisibleText {
    private(set) var units: [UInt16] = []
    private(set) var positions: [Int] = []
    
    init(_ text: String) {
        for (position, unit) in text.utf16.enumerated() where !Self.invisible.contains(unit) {
            units.append(unit)
            positions.append(position)
        }
    }
    
    /// Spaces and new lines, and the character that the editor puts in an empty line.
    private static let invisible: Set<UInt16> = [0x9, 0xA, 0xD, 0x20, 0xA0, 0x2005, 0x200B, 0x2028, 0x2029]
}

extension NSAttributedString {
    /// The text without the characters that only the editor with formatting needs.
    var withoutEditorSpaces: String {
        string.replacingOccurrences(of: "\u{200B}", with: "").replacingOccurrences(of: "\u{A0}", with: " ").replacingOccurrences(of: String.lineSpace, with: " ")
    }
}

private extension String {
    /// For comparing two texts, whatever happened to digits, signs and spaces.
    var lettersAndPictures: [Character] {
        Array(filter { $0.isLetter || (!$0.isASCII && !$0.isWhitespace) })
    }
    
    var escapedForHTML: String {
        replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// How the message box stands with formatting.
struct FormattingState {
    /// The bar is closed, and the message keeps its formatting.
    var isBarClosed = false
    /// Someone was writing in the editor with formatting, and goes on in the plain message box.
    var isLeaving = false
}

/// Set while a message is on its way to the editor with formatting.
struct FormattingRequest {
    /// What was selected in the plain message box.
    let selection: NSRange
    /// What to do with it.
    let format: FormatType?
}

/// What the plain message box needs to know about formatting.
struct FormattingOffer {
    /// Opens the bar, and with a format also applies that to the selected words. `nil` while the bar is open or nobody is writing.
    var open: ((FormatType?) -> Void)?
    /// The keyboard leaves with the other editor, so the plain message box takes it when it appears.
    var takesKeyboard = false
}
