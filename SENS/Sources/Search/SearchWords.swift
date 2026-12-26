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
    /// Whether the member has typed too little to look for unfinished words. "IT" is still found.
    private let isShort: Bool
    
    init(_ query: String) {
        words = Self.words(of: query.replacing(/([[:alpha:]])([0-9])/) { "\($0.1) \($0.2)" }) // "sector1"
        isShort = words.joined().count < 3
    }
    
    /// Whether the name of a branch has these words. Some may be in the name of the room instead, for example "anunturi cluj".
    func matches(space: String, room: String) -> Bool {
        matches(Self.words(of: space), name: Self.words(of: room), ignoring: Self.spaceFillers)
    }
    
    /// Whether an office has these words. Some may be in the person's name instead, for example "maria cluj", but not those of an
    /// office, because people can type anything into their name.
    func matches(office: String, person: String) -> Bool {
        let name = Self.words(of: person).filter { !$0.hasSuffix(Self.president) && !Self.officeStems.contains($0) }
        return matches(Self.words(of: office), name: name, ignoring: Self.spaceFillers + Self.officeFillers)
    }
    
    /// Whether an office has at least one of the words.
    func touches(office: String) -> Bool {
        let office = Self.words(of: office)
        return words.contains { isWord($0, in: office) }
    }
    
    /// Whether an office has no other words than these, like "Vicepreședinte" in a search for "vicepresedinte".
    func coversAll(of office: String) -> Bool {
        coversAll(of: Self.words(of: office))
    }
    
    // MARK: - Private
    
    private static let president = "presedint"
    
    /// The part that all forms of a word have in common, for example of "consiliu", "consiliul" and "consilier".
    private static let officeStems = ["arbitr", "cenzor", "comisi", "comitet", "consili", "coordona", "secretar"]
    private static let stems = officeStems + spaceFillers + officeFillers + ["general", "nation", "sector"]
    private static let abbreviations = ["cn": ["consili", "nation"], "dept": ["departament"], "sg": ["secretar", "general"], "vp": ["vicepresedint"]]
    
    /// People add these, but the names don't have them everywhere: "filiala Cluj", "președintele partidului", "șef departament IT".
    private static let spaceFillers = ["filial", "judet", "napoca", "organizati", "partid", "sens"]
    private static let officeFillers = ["departament", "echip", "membr", "responsabil", "sef"]
    private static let littleWords = ["a", "ai", "al", "ale", "cu", "de", "din", "in", "la", "pe", "pentru", "si", "toate", "toti"]
    
    /// Alone, these are no search for a place: "general" is one for the room "General", not for everything in "SENS General".
    private static let vagueWords = ["filial", "general", "sens"]
    
    /// The words of a text in the form in which they're compared.
    private static func words(of text: String) -> [String] {
        let text = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var words = [String]()
        for word in text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init) {
            if let prefix = words.last, ["co", "vice"].contains(prefix), president.hasPrefix(word) || word.hasPrefix(president) {
                words[words.count - 1] = simplified(prefix + word) // "co-președinte"
            } else if words.last == "s", word.allSatisfy(\.isNumber) {
                words[words.count - 1] = "sector" // "S1"
                words.append(word)
            } else {
                words += abbreviations[word] ?? [simplified(word)]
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
    
    private func matches(_ place: [String], name: [String], ignoring fillers: [String]) -> Bool {
        let isPlaceMeant = words.contains { isWord($0, in: place.filter { !Self.vagueWords.contains($0) }) }
            || coversAll(of: place)
            || (words.contains { isWord($0, in: place) } && words.contains { !isWord($0, in: place) && isWord($0, in: name) })
        return isPlaceMeant && words.allSatisfy { isFiller($0, of: fillers) || isWord($0, in: place + name) }
    }
    
    private func coversAll(of place: [String]) -> Bool {
        place.allSatisfy { part in words.contains { isWord($0, in: [part]) } }
    }
    
    /// Also "fil." and "jud.", and the word that the member is just typing: "copresedinte di" on the way to "din Prahova".
    private func isFiller(_ word: String, of fillers: [String]) -> Bool {
        let isLast = word == words.last
        return fillers.contains { $0 == word || ($0.hasPrefix(word) && (isLast || word.count >= 3)) }
            || (isLast && Self.littleWords.contains { $0.hasPrefix(word) })
    }
    
    private func isWord(_ word: String, in others: [String]) -> Bool {
        others.contains { other in
            guard !isShort else { return other == word }
            return other.hasPrefix(word)
                // People say "președinte" for a branch's "copreședinte" as well.
                || (other.hasSuffix(Self.president) && Self.president.hasPrefix(word))
                // "Prahovei", "Clujului"
                || ["ei", "ului"].contains { word.hasSuffix($0) && word.count >= $0.count + 3 && other.hasPrefix(word.dropLast($0.count)) }
        }
    }
}
