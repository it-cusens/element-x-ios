//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

nonisolated extension MessageSearch {
    /// The same search in the query language of the SDK's index, which holds the messages of all conversations. There's none for an
    /// empty search.
    ///
    /// The index only finds words that are spelled exactly as typed, any one of them is enough, and it fails at "19:00". So every
    /// word becomes a choice of all its forms and spellings.
    var indexQuery: String? {
        let words = terms.flatMap { term in
            zip(term.words, term.spellings).enumerated().compactMap { index, typed in
                IndexWord(typed.0, typed: typed.1, mayBeUnfinished: term.mayBeUnfinished && index == term.words.count - 1)
            }
        }
        return words.isEmpty ? nil : words.map(\.query).joined(separator: " ")
    }
}

private nonisolated struct IndexWord {
    /// The index leaves out words with 40 bytes or more, and fails if it's asked for them. A letter with a diacritic has two.
    private static let longestIndexed = 39
    private static let longestTyped = 37
    /// With so many letters it's enough how a word begins. Otherwise "masă" would find "mașină" as well.
    private static let longRoot = 5
    
    private var beginnings = Set<String>()
    private var wholeWords = Set<String>()
    
    /// There's none for what the index doesn't have, such as an emoji or the long ID in a link.
    init?(_ word: MessageSearch.Word, typed: String, mayBeUnfinished: Bool) {
        guard typed.utf8.count <= Self.longestTyped, word.text.utf8.count <= Self.longestTyped,
              (typed + word.text).unicodeScalars.allSatisfy(\.isInIndex) else { return nil }
        for (root, forms) in word.forms {
            if root.count >= Self.longRoot {
                beginnings.formUnion(Spelling.beginnings(of: root))
            } else {
                wholeWords.formUnion(forms.flatMap(Spelling.all))
            }
        }
        if mayBeUnfinished {
            beginnings.formUnion(Spelling.beginnings(of: word.text) + [typed])
        } else {
            wholeWords.insert(typed)
        }
    }
    
    var query: String {
        var choices = beginnings.sorted().map { (first: $0, next: $0.nextBeginning) }
            .filter { max($0.first.utf8.count, $0.next.utf8.count) <= Self.longestIndexed }
            .map { "body:[\($0.first) TO \($0.next)}" }
        if !wholeWords.isEmpty { choices.append("body:IN [\(wholeWords.sorted().joined(separator: " "))]") }
        return "+(\(choices.joined(separator: " OR ")))"
    }
}

/// How a word may be written in the messages: with diacritics or without, or with only some of them.
private nonisolated enum Spelling {
    private static let romanian: [Character: [Character]] = ["a": ["a", "ă", "â"], "i": ["i", "î"], "s": ["s", "ș"], "t": ["t", "ț"]]
    private static let ofOlderPhones = romanian.merging(["s": ["s", "ş"], "t": ["t", "ţ"]]) { $1 }
    /// Mostly for names, such as "László".
    private static let hungarian: [Character: [Character]] = ["a": ["a", "á"], "e": ["e", "é"], "i": ["i", "í"],
                                                              "o": ["o", "ó", "ö", "ő"], "u": ["u", "ú", "ü", "ű"]]
    
    /// With this many, the index still answers in a few milliseconds.
    private static let most = 50
    
    static func all(of word: String) -> [String] {
        [romanian, ofOlderPhones, hungarian].map { choices(for: word, in: $0) }.filter { count($0) <= most }.flatMap { choices in
            choices.reduce([""]) { beginnings, letters in beginnings.flatMap { beginning in letters.map { beginning + String($0) } } }
        }
    }
    
    /// A long word can have thousands of spellings. Then its beginning has to do.
    static func beginnings(of word: String) -> [String] {
        var beginning = word
        while count(choices(for: beginning, in: romanian)) > most { beginning.removeLast() }
        return all(of: beginning)
    }
    
    private static func choices(for word: String, in alphabet: [Character: [Character]]) -> [[Character]] {
        word.enumerated().map { offset, letter in
            let letters = alphabet[letter] ?? [letter]
            // "ă" and "â" don't begin a word, and "î" is only there.
            let isElsewhere = (letter == "a" && offset == 0) || (letter == "i" && offset > 0)
            return isElsewhere ? letters.filter { !["ă", "â", "î"].contains($0) } : letters
        }
    }
    
    private static func count(_ choices: [[Character]]) -> Int {
        // It stops early, because the number for a long word is too big for an Int.
        choices.reduce(1) { $0 > most ? $0 : $0 * $1.count }
    }
}

private nonisolated extension Unicode.Scalar {
    /// Everything else separates words there, or has a meaning in the query.
    var isInIndex: Bool {
        properties.isAlphabetic || properties.numericType != nil
    }
}

private nonisolated extension String {
    /// The first text in the order of the index that comes after everything with this beginning.
    var nextBeginning: String {
        var scalars = unicodeScalars
        guard let last = scalars.popLast() else { return self }
        let next = (last.value + 1...0x10FFFF).lazy.compactMap(Unicode.Scalar.init).first { $0.isInIndex && !$0.properties.isUppercase }
        scalars.append(next ?? last)
        return String(scalars)
    }
}
