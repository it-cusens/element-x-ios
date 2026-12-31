//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// What a member types to find messages, for example "sedinta cluj".
///
/// A message is found if it has all the words, in any order. Capitals and diacritics don't matter, a word may be unfinished, and another
/// ending of the same word counts too: "ședință" also finds "ședinței" and "ședințele".
nonisolated struct MessageSearch: Equatable {
    let terms: [Term]
    
    /// Whether there's nothing to look for yet.
    var isEmpty: Bool {
        terms.isEmpty
    }
    
    init(_ query: String) {
        let typed = query.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).map(String.init).map { term in
            let words = Word.all(in: term).map { (word: $0.word, spelling: term[$0.range].lowercased()) }
            // "link-ul" is "link", just like "linkul".
            return words.count > 1 && words.last?.word.isJustAnEnding == true ? words.dropLast() : words
        }
        .filter { !$0.isEmpty }
        let words = typed.joined().map(\.word.text)
        let letters = words.joined()
        guard letters.count > 1 || !letters.allSatisfy(\.isLetter) else {
            terms = [] // One letter isn't a search yet.
            return
        }
        terms = typed.enumerated().map { index, term in
            let last = term.last?.word.text ?? ""
            // "la" and "2" begin too many other words. But the last word of several may be unfinished, unless it's a number.
            let isLastOfSeveral = words.count > 1 && index == typed.count - 1
            return Term(words: term.map(\.word),
                        spellings: term.map(\.spelling),
                        mayBeUnfinished: last.count >= 3 || (isLastOfSeveral && !last.allSatisfy(\.isNumber)))
        }
    }
    
    func matches(_ words: MessageWords) -> Bool {
        !isEmpty && terms.allSatisfy { term in words.words.indices.contains { term.isIn(words.words, at: $0) } }
    }
    
    /// Where the words are in a text, in the order of the text.
    func ranges(in text: String) -> [Range<String.Index>] {
        let found = Word.all(in: text)
        let words = found.map(\.word)
        return found.indices.filter { index in
            terms.contains { term in
                term.words.indices.contains { term.isIn(words, at: index - $0) }
            }
        }
        .map { found[$0].range }
    }
}

/// The words of a message in the form in which a search compares them.
nonisolated struct MessageWords: Equatable {
    fileprivate let words: [MessageSearch.Word]
    
    init(_ text: String) {
        words = MessageSearch.Word.all(in: text).map(\.word)
    }
}

nonisolated extension MessageSearch {
    /// What a member typed between two spaces. "19:00" has two words, which must also follow each other in the message.
    struct Term: Equatable {
        let words: [Word]
        /// The words as the member spelled them, with their diacritics.
        let spellings: [String]
        /// Whether the last word may be just the beginning of one.
        let mayBeUnfinished: Bool
        
        func isIn(_ others: [Word], at start: Int) -> Bool {
            guard start >= 0, start + words.count <= others.count else { return false }
            return words.indices.allSatisfy { index in
                let (word, other) = (words[index], others[start + index])
                return word.isSame(as: other) || (mayBeUnfinished && index == words.count - 1 && other.text.hasPrefix(word.text))
            }
        }
    }
    
    struct Word: Equatable {
        /// Without capitals and diacritics.
        let text: String
        /// Without its ending, so that "ședință" and "ședinței" are the same.
        let stem: String
        /// For endings that can belong to the word itself: "facturi" is "fact" like "acturi", or "factur" like "factură".
        let otherStem: String?
        
        init(_ text: some StringProtocol) {
            self.text = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            (stem, otherStem) = Self.stems(of: self.text)
        }
        
        /// The words of a text and where they are. An emoji is a word too, everything else only separates them.
        static func all(in text: String) -> [(word: Word, range: Range<String.Index>)] {
            var words = [(Word, Range<String.Index>)]()
            var index = text.startIndex
            while index < text.endIndex {
                let start = index
                text.formIndex(after: &index)
                if text[start].isLetter || text[start].isNumber {
                    index = text[index...].firstIndex { !$0.isLetter && !$0.isNumber } ?? text.endIndex
                    words.append((Word(text[start..<index]), start..<index))
                } else if text[start].isEmoji {
                    words.append((Word(text[start].withoutSkinTone), start..<index))
                }
            }
            return words
        }
        
        func isSame(as other: Word) -> Bool {
            stem == other.stem || stem == other.otherStem || otherStem == other.stem
        }
    }
}

// MARK: - Endings

nonisolated extension MessageSearch.Word {
    /// The endings of nouns and adjectives, without diacritics, the longest first. The number says how many of their letters can belong
    /// to the word itself.
    private static let endings: [(text: String, ofWord: Int)] = [
        ("urilor", 2), ("iului", 1), ("iilor", 1), ("urile", 2), ("elui", 0), ("elor", 0), ("ilor", 0), ("ului", 0), ("iile", 1), ("iul", 1),
        ("uri", 2), ("ele", 0), ("ile", 0), ("ul", 0), ("ii", 1), ("ea", 0), ("ei", 0), ("a", 0), ("e", 0), ("i", 0), ("u", 0)
    ]
    
    /// Without the last letter, these two would be "iasă" and "Iulia".
    private static let withoutEnding: Set = ["iasi", "iulie"]
    
    var isJustAnEnding: Bool {
        text.count > 1 && Self.endings.contains { $0.text == text }
    }
    
    private static func ending(of word: String) -> (text: String, ofWord: Int)? {
        guard !withoutEnding.contains(word) else { return nil }
        return endings.first { word.hasSuffix($0.text) && word.count >= $0.text.count + 3 }
    }
    
    private static func stems(of word: String) -> (String, String?) {
        guard let ending = ending(of: word) else { return (sameVowels(word), nil) }
        var stem = word.dropLast(ending.text.count)
        let otherStem = ending.ofWord == 0 ? nil : String(stem + ending.text.prefix(ending.ofWord))
        if ending.text.hasPrefix("i"), stem.hasSuffix("z") {
            stem = stem.dropLast() + "d" // "stradă", "străzi"
        }
        return (sameVowels(String(stem)), otherStem)
    }
    
    /// Some vowels change with the ending.
    private static func sameVowels(_ stem: String) -> String {
        if stem.hasSuffix("iat") || (stem.count > 4 && stem.hasSuffix("ian")) {
            stem.dropLast(2) + "e" + stem.suffix(1) // "piață", "piețe" and "politician", "politicieni"
        } else if stem.count > 4, stem.hasSuffix("ean") {
            stem.dropLast(2) + "n" // "cetățean", "cetățeni"
        } else if stem.count > 4, let vowels = stem.range(of: "oa", options: .backwards) {
            stem.replacingCharacters(in: vowels, with: "o") // "școală", "școli"
        } else {
            stem
        }
    }
    
    /// How the word begins with other endings: "școal" and "școl".
    private var roots: Set<String> {
        var roots: Set = [String(text.dropLast(Self.ending(of: text)?.text.count ?? 0)), stem]
        if let otherStem { roots.insert(otherStem) }
        if stem.hasSuffix("d") { roots.insert(stem.dropLast() + "z") }
        if stem.hasSuffix("iet") || stem.hasSuffix("ien") { roots.insert(stem.dropLast(2) + "a" + stem.suffix(1)) }
        if stem.hasSuffix("en") { roots.insert(stem.dropLast() + "an") }
        if let vowel = stem.lastIndex(of: "o") { roots.insert(stem[...vowel] + "a" + stem[vowel...].dropFirst()) }
        return roots
    }
    
    /// All forms of the word that count as the same, also many that don't exist, for each of their beginnings.
    var forms: [String: [String]] {
        var forms = [String: [String]]()
        for root in roots {
            let words = ([""] + Self.endings.map(\.text)).map { root + $0 }.filter { isSame(as: Self($0)) }
            if !words.isEmpty { forms[root] = words }
        }
        return forms
    }
}

private nonisolated extension Character {
    var isEmoji: Bool {
        guard let scalar = unicodeScalars.first else { return false }
        return scalar.properties.isEmojiPresentation || (scalar.properties.isEmoji && unicodeScalars.count > 1)
    }
    
    var withoutSkinTone: String {
        String(String.UnicodeScalarView(unicodeScalars.filter { !$0.properties.isEmojiModifier }))
    }
}
