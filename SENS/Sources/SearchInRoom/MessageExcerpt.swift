//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// The part of a message that shows in the list, on one line and with the found words in it.
nonisolated struct MessageExcerpt: Equatable {
    /// Two lines on the screen are longer, so a word that begins before this always shows.
    private static let surelyShown = 50
    private static let longest = 300
    
    let text: String
    let foundWords: [Range<String.Index>]
    
    init(of text: String, for search: MessageSearch) {
        var line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let found = search.ranges(in: line)
        // A short word like "de" is often found long before the one that matters.
        let first = found.first { line[$0].count > 2 } ?? found.first
        if let first, line.distance(from: line.startIndex, to: first.lowerBound) > Self.surelyShown {
            // A few words before it.
            let start = line.index(first.lowerBound, offsetBy: -Self.surelyShown / 2)
            let wordStart = line[start..<first.lowerBound].firstIndex(of: " ") ?? first.lowerBound
            line = "…" + line[wordStart...].drop { $0 == " " }
        }
        self.text = String(line.prefix(Self.longest))
        foundWords = search.ranges(in: self.text).reduce(into: []) { [text = self.text] marks, word in
            if let last = marks.last, text[last.upperBound..<word.lowerBound].count < 2, !text[last.upperBound..<word.lowerBound].contains(" ") {
                marks[marks.count - 1] = last.lowerBound..<word.upperBound // One mark for "19:00".
            } else {
                marks.append(word)
            }
        }
    }
}
