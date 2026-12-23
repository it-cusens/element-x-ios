//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Testing

struct SameNamesTests {
    @Test("Someone whose name is unique is shown with the name alone")
    func uniqueName() {
        let maria = UserProfile(userID: "@maria.pop:cusens.eu", displayName: "Maria Pop")
        let sameNames = SameNames([maria, UserProfile(userID: "@ion.pop:cusens.eu", displayName: "Ion Pop")])
        
        #expect(sameNames.details(for: maria) == nil)
        #expect(sameNames.title(for: maria) == "Maria Pop")
    }
    
    @Test("People with the same name get their short address too", arguments: ["Maria Pop", "maria pop", "Mária  Pop "])
    func sharedName(otherName: String) {
        let maria = UserProfile(userID: "@maria.pop:cusens.eu", displayName: "Maria Pop")
        let otherMaria = UserProfile(userID: "@maria.pop2:cusens.eu", displayName: otherName)
        let sameNames = SameNames([maria, otherMaria])
        
        #expect(sameNames.details(for: maria) == "maria.pop")
        #expect(sameNames.details(for: otherMaria) == "maria.pop2")
        #expect(sameNames.title(for: maria) == "maria.pop")
    }
    
    @Test("The same person twice in a list doesn't count as two people")
    func repeatedPerson() {
        let maria = UserProfile(userID: "@maria.pop:cusens.eu", displayName: "Maria Pop")
        
        #expect(SameNames([maria, maria]).details(for: maria) == nil)
    }
    
    @Test("Someone from another server always shows the full address")
    func stranger() {
        let stranger = UserProfile(userID: "@maria.pop:example.org", displayName: "Maria Pop")
        
        #expect(SameNames([stranger]).details(for: stranger) == "@maria.pop:example.org")
    }
    
    @Test("Someone without a name is shown with the short address once")
    func missingName() {
        let maria = UserProfile(userID: "@maria.pop:cusens.eu")
        let sameNames = SameNames([maria])
        
        #expect(sameNames.title(for: maria) == "maria.pop")
        #expect(sameNames.details(for: maria) == nil)
    }
}
