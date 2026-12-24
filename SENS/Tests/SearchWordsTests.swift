//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Testing

struct SearchWordsTests {
    @Test("An office is found by its branch, without diacritics and in any order", arguments: [
        "Copresedinte Prahova", "prahova copreședinte", "co-președinte prahova", "CO PRESEDINTE PRAHOVA", "copreşedinte prahova",
        "copresedintii din Prahova", "presedinte prahova", "copreședinta filialei Prahova", "copreședinte SENS Prahova",
        "cop", "copres pra", "prahova"
    ])
    func branchOffice(query: String) {
        #expect(SearchWords(query).find("Copreședinte · Prahova"))
    }
    
    @Test("An office isn't found by a search for another one", arguments: [
        "Copresedinte Cluj", "vicepresedinte prahova", "secretar prahova", "copresedinte prahova maria", "residinte", "hova", "", " ", "-", "de", "din"
    ])
    func otherOffice(query: String) {
        #expect(!SearchWords(query).find("Copreședinte · Prahova"))
    }
    
    @Test("People find an office with the words that they use for it", arguments: [
        ("vicepreședinții cluj", "Vicepreședinte · Cluj"),
        ("vice președintă cluj", "Vicepreședinte · Cluj"),
        ("președinte cluj", "Vicepreședinte · Cluj"),
        ("vicep", "Vicepreședinte"),
        ("secretara generala iasi", "Secretar General · Iași"),
        ("coordonator IT", "Coordonare · IT"),
        ("coordonatoare departamentul it", "Coordonare · IT"),
        ("IT", "Coordonare · IT"),
        ("consilier filiala cluj", "Consiliul Filialei · Cluj"),
        ("consilier national", "Consiliul Național"),
        ("comitet politic cluj", "Comitetul Politic (Cluj)"),
        ("arbitri", "Comisia Națională de Arbitraj"),
        ("cenzori cluj", "Comisia de Cenzori · Cluj"),
        ("echipa social media", "Coordonare · Echipa Social Media (Cluj)"),
        ("youth", "Consiliul SENS Youth"),
        ("bistrita-nasaud", "Copreședinte · Bistrița-Năsăud")
    ])
    func everydayWords(query: String, office: String) {
        #expect(SearchWords(query).find(office))
    }
    
    @Test("Few letters and parts of words don't find other offices", arguments: [
        ("co presedinte constanta", "Vicepreședinte · Constanța"),
        ("it", "Coordonare · Italia"),
        ("olt", "Coordonare · Dezvoltare"),
        ("sens cluj", "Copreședinte · Iași"),
        ("co", "Copreședinte")
    ])
    func otherWords(query: String, office: String) {
        #expect(!SearchWords(query).find(office))
    }
    
    @Test("Some of the words may be in the name, but not all of them")
    func name() {
        #expect(SearchWords("maria cluj").find("Copreședinte · Cluj", name: "Maria Pop"))
        #expect(SearchWords("copreședinte pop").find("Copreședinte · Cluj", name: "Maria Pop"))
        #expect(SearchWords("anunt cluj").find("Cluj", name: "Anunțuri"))
        #expect(!SearchWords("maria pop").find("Copreședinte · Cluj", name: "Maria Pop"), "A name alone is what the server searches")
        #expect(!SearchWords("ion cluj").find("Copreședinte · Cluj", name: "Maria Pop"))
    }
    
    @Test("A kind of place alone finds the offices that name it")
    func kindOfPlace() {
        #expect(SearchWords("filiala").find("Consiliul Filialei · Cluj"))
        #expect(!SearchWords("filiala").find("Copreședinte · Cluj"))
    }
    
    @Test("An office without a branch has all the words of a search for it")
    func wholeOffice() {
        #expect(SearchWords("vicepresedinte").areAll(of: "Vicepreședinte"))
        #expect(!SearchWords("vicepresedinte").areAll(of: "Vicepreședinte · Cluj"))
        #expect(SearchWords("vicepresedinte cluj").areAll(of: "Vicepreședinte · Cluj"))
    }
}
