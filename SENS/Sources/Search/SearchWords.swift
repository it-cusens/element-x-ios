//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// What a member types to find people by their office and rooms by their branch, for example "copresedinte prahova".
///
/// The order of the words, capitals and diacritics don't matter, and a word may be unfinished. Offices are found in the forms that
/// people say them in, too: "co-președinte", "vicepreședinții", "coordonator".
nonisolated struct SearchWords {
    private let words: [String]
    /// The words that have to be found. Without the others, "filiala Cluj" finds "Copreședinte · Cluj".
    private let importantWords: [String]
    /// Whether the member has typed too little to look for unfinished words. "IT" is still found.
    private let isShort: Bool
    
    init(_ query: String) {
        words = Self.words(of: query)
        let important = words.filter { !Self.fillers.contains($0) }
        importantWords = important.isEmpty ? words : important
        isShort = words.joined().count < 3
    }
    
    /// Whether an office or the name of a branch has these words. Some may be in the name of the person or the room instead.
    func find(_ place: String, name: String = "") -> Bool {
        guard touch(place) else { return false }
        let all = Self.words(of: place) + Self.words(of: name)
        return importantWords.allSatisfy { isWord($0, in: all) }
    }
    
    /// Whether an office or the name of a branch has at least one of the words.
    func touch(_ place: String) -> Bool {
        let place = Self.words(of: place)
        return words.contains { isWord($0, in: place) }
    }
    
    /// Whether an office has no other words than these, like "Vicepreședinte" in a search for "vicepresedinte".
    func areAll(of office: String) -> Bool {
        Self.words(of: office).allSatisfy { part in words.contains { isWord($0, in: [part]) } }
    }
    
    // MARK: - Private
    
    private static let president = "presedint"
    
    /// The part that all forms of a word have in common, for example of "consiliu", "consiliul" and "consilier".
    private static let stems = ["arbitr", "cenzor", "comisi", "comitet", "consili", "coordona", "departament", "echip", "filial", "general", "nation",
                                "secretar"]
    
    /// People add these, but not every office has them: "filiala Cluj", "departamentul IT", "președintele SENS".
    private static let fillers: Set = ["comisi", "departament", "echip", "filial", "sens"]
    
    private static let littleWords: Set = ["a", "ai", "al", "ale", "cu", "de", "din", "in", "la", "pe", "pentru", "si"]
    
    /// The words of a text in the form in which they're compared.
    static func words(of text: String) -> [String] {
        let text = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var words = [String]()
        for word in text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            if let prefix = words.last, ["co", "vice"].contains(prefix), president.hasPrefix(word) || word.hasPrefix(president) {
                words[words.count - 1] = simplified(prefix + word) // "co-președinte"
            } else {
                words.append(simplified(String(word)))
            }
        }
        return words.filter { !littleWords.contains($0) }
    }
    
    private static func simplified(_ word: String) -> String {
        if let end = word.range(of: president)?.upperBound {
            return String(word[..<end])
        }
        return stems.first { word.hasPrefix($0) } ?? word
    }
    
    private func isWord(_ word: String, in others: [String]) -> Bool {
        others.contains { other in
            guard !isShort else { return other == word }
            // People say "președinte" for a branch's "copreședinte" as well.
            return other.hasPrefix(word) || (other.hasSuffix(Self.president) && Self.president.hasPrefix(word))
        }
    }
}
