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
        "copreședintele Prahovei", "toți copreședinții din județul Prahova", "copresedinte partid prahova", "copresedinte fil. prahova",
        "cop", "copres pra", "copresedinte di", "copresedinte fi", "prahova"
    ])
    func branchOffice(query: String) {
        #expect(SearchWords(query).matches(office: "Copreședinte · Prahova", person: ""))
    }
    
    @Test("An office isn't found by a search for another one", arguments: [
        "Copresedinte Cluj", "vicepresedinte prahova", "secretar prahova", "copresedinte prahova maria", "residinte", "hova", "", " ", "-", "de", "din"
    ])
    func otherOffice(query: String) {
        #expect(!SearchWords(query).matches(office: "Copreședinte · Prahova", person: ""))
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
        ("bistrita-nasaud", "Copreședinte · Bistrița-Năsăud"),
        ("copresedinte cluj-napoca", "Copreședinte · Cluj"),
        ("vicepresedintele Clujului", "Vicepreședinte · Cluj"),
        ("copresedinte bucurestiului", "Copreședinte · București"),
        ("responsabil IT", "Coordonare · IT"),
        ("șef dept. IT", "Coordonare · IT"),
        ("membru consiliu cluj", "Consiliul Filialei · Cluj"),
        ("copresedinte sectorul 1", "Copreședinte · Sector 1"),
        ("copresedintele sectorului 1", "Copreședinte · Sector 1"),
        ("sector1", "Copreședinte · Sector 1"),
        ("S1", "Copreședinte · Sector 1"),
        ("VP cluj", "Vicepreședinte · Cluj"),
        ("SG iasi", "Secretar General · Iași"),
        ("CN", "Consiliul Național")
    ])
    func everydayWords(query: String, office: String) {
        #expect(SearchWords(query).matches(office: office, person: ""))
    }
    
    @Test("Few letters and parts of words don't find other offices", arguments: [
        ("co presedinte constanta", "Vicepreședinte · Constanța"),
        ("it", "Coordonare · Italia"),
        ("olt", "Coordonare · Dezvoltare"),
        ("sens cluj", "Copreședinte · Iași"),
        ("co", "Copreședinte"),
        ("comisia cluj", "Copreședinte · Cluj"),
        ("sector 2", "Copreședinte · Sector 1"),
        ("S1", "Copreședinte · Sector 2"),
        ("general", "Secretar General · Iași"),
        ("sens", "Consiliul SENS Youth"),
        ("filiala", "Consiliul Filialei · Cluj")
    ])
    func otherWords(query: String, office: String) {
        #expect(!SearchWords(query).matches(office: office, person: ""))
    }
    
    @Test("Some of the words may be in the name, but not all of them")
    func name() {
        #expect(SearchWords("maria cluj").matches(office: "Copreședinte · Cluj", person: "Maria Pop"))
        #expect(SearchWords("copreședinte pop").matches(office: "Copreședinte · Cluj", person: "Maria Pop"))
        #expect(SearchWords("anunt cluj").matches(space: "Filiala Cluj", room: "Anunțuri"))
        #expect(!SearchWords("maria pop").matches(office: "Copreședinte · Cluj", person: "Maria Pop"), "A name alone is what the server searches")
        #expect(!SearchWords("ion cluj").matches(office: "Copreședinte · Cluj", person: "Maria Pop"))
    }
    
    @Test("An office that someone typed into their name doesn't count", arguments: ["copresedinte cluj", "coordonare cluj", "consiliul cluj"])
    func officeInName(query: String) {
        #expect(!SearchWords(query).matches(office: "Secretar · Cluj", person: "Maria Copreședinte Coordonare Consiliul"))
    }
    
    @Test("Rooms are found by the name of their branch, together with their own", arguments: [
        ("anunturi cluj", true), ("cluj", true), ("filiala cluj", true), ("Clujului", true), ("SENS Cluj-Napoca", true),
        ("anunturi", false), ("filiala", false), ("cluj iasi", false), ("sef cluj", false)
    ])
    func branchRoom(query: String, isFound: Bool) {
        #expect(SearchWords(query).matches(space: "Filiala Cluj", room: "Anunțuri") == isFound)
    }
    
    @Test("A search for the room General doesn't find everything in the space of the same name", arguments: [
        ("sens general", true), ("anunturi general", true), ("general", false), ("gen", false), ("sens", false), ("anunturi sens", true)
    ])
    func generalSpace(query: String, isFound: Bool) {
        #expect(SearchWords(query).matches(space: "SENS General", room: "Anunțuri") == isFound)
    }
    
    @Test("An office without a branch has all the words of a search for it")
    func wholeOffice() {
        #expect(SearchWords("vicepresedinte").coversAll(of: "Vicepreședinte"))
        #expect(!SearchWords("vicepresedinte").coversAll(of: "Vicepreședinte · Cluj"))
        #expect(SearchWords("vicepresedinte cluj").coversAll(of: "Vicepreședinte · Cluj"))
    }
}
