//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct MessageSearchTests {
    private let message = "Ședința filialei Cluj e joi, la 19:00, în str. Școlii nr. 5. Detalii: Buget_2027.pdf"
    
    @Test("A message is found by its words in any order, without diacritics or capitals and also unfinished", arguments: [
        "Ședința", "sedinta", "SEDINTA", "şedinţa", "sedi", "cluj sedinta", "ședința cluj joi", "sedinta la", "sedinta l", "buget 2027", "buget_2027.pdf",
        "pdf", "19:00", "nr 5", "joi, cluj", "\"cluj\"", " cluj ", "la", "e joi"
    ])
    func found(query: String) {
        #expect(matches(query, message))
    }
    
    @Test("A message isn't found if a word is missing, only inside another one, or too short to be unfinished", arguments: [
        "", " ", "-", "s", "e", "sedinta iasi", "dinta", "lu", "fi", "fi cluj", "00:19", "19:30", "joi 1", "nr 50", "👍"
    ])
    func notFound(query: String) {
        #expect(!matches(query, message))
    }
    
    @Test("Other endings of a word count too", arguments: [
        ["ședință", "ședința", "ședinței", "ședințe", "ședințele", "ședințelor"],
        ["filială", "filiala", "filialei", "filialele", "filialelor"],
        ["anunț", "anunțul", "anunțului", "anunțuri", "anunțurile", "anunțurilor"],
        ["comisie", "comisia", "comisiei", "comisii", "comisiile", "comisiilor"],
        ["cotizație", "cotizația", "cotizații", "cotizațiilor"],
        ["președinte", "președintele", "președintelui", "președinți", "președinților"],
        ["membru", "membrul", "membrului", "membri", "membrii", "membrilor"],
        ["consiliu", "consiliul", "consiliului", "consilii", "consiliile"],
        ["adunare", "adunarea", "adunării", "adunări", "adunările"],
        ["stradă", "strada", "străzi", "străzile", "străzilor"],
        ["școală", "școala", "școlii", "școli", "școlile"],
        ["vot", "votul", "votului", "voturi", "voturile"],
        ["București", "Bucureștiul", "Bucureștiului"],
        ["semnătură", "semnătura", "semnături", "semnăturile", "semnăturilor"],
        ["soție", "soția", "soției", "soții", "soțiile"],
        ["piață", "piața", "pieței", "piețe", "piețelor"],
        ["cetățean", "cetățeanul", "cetățeni", "cetățenii", "cetățenilor"],
        ["politician", "politicianul", "politicieni", "politicienilor"],
        ["proces-verbal", "procesul-verbal", "procesului verbal", "procese-verbale"],
        ["link", "linkul", "link-ul", "linkuri", "link-uri"]
    ])
    func endings(words: [String]) {
        for word in words {
            for other in words {
                #expect(matches(word, "a \(other) b"), "\(word) should find \(other)")
                #expect(isInIndex(word, "a \(other) b"), "\(word) should find \(other) in the search tab")
            }
        }
    }
    
    @Test("Words that only begin alike aren't the same", arguments: [
        ("masă", "mașina"), ("votul", "votanți"), ("casele", "casetă"), ("comisia", "comision"), ("Maria", "Satu Mare"), ("martie", "marți"),
        ("Iulia", "iulie"), ("Iași", "să iasă"), ("stație", "statul"), ("sector 2", "Sectorul 3, ora 20:00")
    ])
    func otherWords(query: String, other: String) {
        #expect(!matches(query, other))
    }
    
    @Test("An emoji is a word")
    func emoji() {
        #expect(matches("👍", "Bine👍👍"))
        #expect(matches("❤️", "Mulțumesc ❤️"))
        #expect(matches("👍", "Bine 👍🏽"))
        #expect(!matches("👍", "Bine"))
    }
    
    @Test("The words are marked where they are in the message, whatever they look like there")
    func ranges() {
        #expect(marked("sedinta cluj", in: message) == ["Ședința", "Cluj"])
        #expect(marked("19:00", in: message + " Nu la 19.") == ["19", "00"])
        #expect(marked("scoala", in: message) == ["Școlii"])
        // The diacritics can be characters of their own.
        #expect(marked("sedinta", in: "S\u{326}edint\u{326}ele de azi") == ["S\u{326}edint\u{326}ele"])
        #expect(marked("", in: message).isEmpty == true)
    }
    
    @Test("The list shows the part of a long message in which the words are", arguments: [
        ("Ședința\n\n e joi", "ședința", "Ședința e joi", ["Ședința"]),
        ("Dragi colegi, vă rugăm să confirmați până miercuri dacă ajungeți la ședința de joi", "sedinta joi",
         "…dacă ajungeți la ședința de joi", ["ședința", "joi"]),
        ("De mâine vă rugăm să confirmați până miercuri dacă ajungeți la ședința de la 18:30", "sedinta de la 18:30",
         "…dacă ajungeți la ședința de la 18:30", ["la", "ședința", "de", "la", "18:30"]),
        ("https://docs.example.com/un-link-foarte-lung-fara-niciun-spatiu/statut", "statut", "…statut", ["statut"])
    ])
    func excerpts(text: String, query: String, excerpt: String, foundWords: [String]) {
        let found = MessageExcerpt(of: text, for: MessageSearch(query))
        #expect(found.text == excerpt)
        #expect(found.foundWords.map { String(found.text[$0]) } == foundWords)
    }
    
    // MARK: - The index of all conversations
    
    @Test("The index is asked for all words, with diacritics or without, unfinished, and with other endings", arguments: [
        "sedinta", "ședința", "şedinţa", "sedin", "cluj sedinta", "la sedinta", "19:00", "SEDINTELE", "joi laszlo", "László", "La\u{301}szlo\u{301}", "statut", "👍 cluj"
    ])
    func inIndex(query: String) {
        for text in ["Ședința din Cluj, joi la 19:00, cu László, despre Statut", "sedinta cluj joi la 19:00 laszlo statut"] {
            #expect(isInIndex(query, text), "\(query) should find \(text)")
        }
    }
    
    @Test("The index isn't asked for a part of the words, nor for others that only begin alike", arguments: [
        ("sedinta iasi", "Ședința din Cluj"), ("masă", "mașina"), ("statut", "statul"), ("Maria", "mare"), ("la", "lasă"), ("sector 2", "sectorul 3 în 2026")
    ])
    func notInIndex(query: String, text: String) {
        #expect(!isInIndex(query, text))
    }
    
    @Test("What the index can't read isn't passed on", arguments: [
        ("\"xyz\"", "+(body:[xyz TO xyª} OR body:IN [xyz xyza"), ("+(xyz9)", "+(body:[xyz9 TO xyza}"), ("👍 no 7", "+(body:IN [no nó nö nő]) +(body:IN [7])")
    ])
    func indexQuery(query: String, beginning: String) {
        #expect(MessageSearch(query).indexQuery?.hasPrefix(beginning) == true)
    }
    
    @Test("There's nothing to ask the index without a word that it can have", arguments: [
        "", " ", "-", ":", "👍", "a", "हिन्दी", String(repeating: "ha", count: 20)
    ])
    func noIndexQuery(query: String) {
        #expect(MessageSearch(query).indexQuery == nil)
    }
    
    @Test("A long word or link has a short question to the index too", .timeLimit(.minutes(1)), arguments: [
        "nemaipomenitatatatata", String(repeating: "ha", count: 18), String(repeating: "hasta", count: 7) + "-x",
        "constituționalitatea-legii", "https://example.com/d/1aBcDtTsSaAtTsSaAtTsSaAtTsSaAtTsSaAtTsSaAtTsSaAt/edit"
    ])
    func longWord(query: String) throws {
        #expect(try #require(MessageSearch(query).indexQuery).utf8.count < 20000)
    }
    
    // MARK: - Helpers
    
    private func matches(_ query: String, _ text: String) -> Bool {
        MessageSearch(query).matches(MessageWords(text))
    }
    
    /// Whether the index would find a text. It has the words in small letters, and its order is the one of the bytes.
    private func isInIndex(_ query: String, _ text: String) -> Bool {
        guard let indexQuery = MessageSearch(query).indexQuery else { return false }
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return indexQuery.components(separatedBy: "+(").dropFirst().allSatisfy { choices in
            choices.matches(of: /body:\[(\S+) TO (\S+)}/).contains { range in
                words.contains { !isBefore($0, String(range.1)) && isBefore($0, String(range.2)) }
            } || choices.firstMatch(of: /IN \[(.+)\]/).map { set in
                words.contains { set.1.split(separator: " ").contains(Substring($0)) }
            } == true
        }
    }
    
    private func isBefore(_ word: String, _ other: String) -> Bool {
        word.utf8.lexicographicallyPrecedes(other.utf8)
    }
    
    private func marked(_ query: String, in text: String) -> [String] {
        MessageSearch(query).ranges(in: text).map { String(text[$0]) }
    }
}
