//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import MatrixRustSDK
import Testing

struct ShortAddressTests {
    @Test("Addresses on our server are shortened, everything else stays as it is", arguments: [
        ("@maria.pop:cusens.eu", "maria.pop"),
        ("#general:cusens.eu", "#general"),
        ("@maria.pop:example.org", "@maria.pop:example.org"),
        ("@maria.pop:cusens.eu.example.org", "@maria.pop:cusens.eu.example.org"),
        ("@maria.pop:notcusens.eu", "@maria.pop:notcusens.eu"),
        ("!room:cusens.eu", "!room:cusens.eu"),
        ("maria.pop", "maria.pop")
    ])
    func addresses(address: String, expected: String) {
        #expect(ShortAddress.of(address) == expected)
    }
    
    @Test("A sender shows with their name, and with the short address if others have the same name or there is none", arguments: [
        ("Maria Pop", false, "Maria Pop"),
        ("Maria Pop", true, "Maria Pop (maria.pop)"),
        (nil, false, "maria.pop")
    ])
    func sender(name: String?, isAmbiguous: Bool, expected: String) {
        let sender = makeSender("@maria.pop:cusens.eu", name: name, isAmbiguous: isAmbiguous)
        #expect(sender.disambiguatedDisplayName == expected)
        #expect(sender.id == "@maria.pop:cusens.eu")
    }
    
    @Test("A sender from another server keeps the full address")
    func strangeSender() {
        #expect(makeSender("@maria.pop:example.org", name: "Maria Pop", isAmbiguous: true).disambiguatedDisplayName == "Maria Pop (@maria.pop:example.org)")
        // Without a name, Element shows the full address by itself, and the avatar the "M" instead of an "@".
        #expect(makeSender("@maria.pop:example.org", name: nil, isAmbiguous: false).displayName == nil)
    }
    
    @Test("Invitations and name changes show the short address instead of a missing name")
    func roomEvents() {
        let builder = RoomStateEventStringBuilder(userID: "@me:cusens.eu")
        
        let invitation = builder.buildString(for: .invited,
                                             reason: nil,
                                             memberUserID: "@ion.radu:cusens.eu",
                                             memberDisplayName: nil,
                                             sender: makeSender("@maria.pop:cusens.eu", name: nil, isAmbiguous: false),
                                             isOutgoing: false)
        #expect(invitation == L10n.stateEventRoomInvite("maria.pop", "ion.radu"))
        
        let nameChange = builder.buildProfileChangeString(displayName: "Maria Pop",
                                                          previousDisplayName: "Maria",
                                                          avatarURLString: nil,
                                                          previousAvatarURLString: nil,
                                                          memberID: "@maria.pop:cusens.eu",
                                                          memberDisplayName: "Maria Pop",
                                                          memberIsYou: false)
        #expect(nameChange == L10n.stateEventDisplayNameChangedFrom("maria.pop", "Maria", "Maria Pop"))
    }
    
    private func makeSender(_ id: String, name: String?, isAmbiguous: Bool) -> TimelineItemSender {
        TimelineItemSender(senderID: id, senderProfile: .ready(displayName: name, displayNameAmbiguous: isAmbiguous, avatarUrl: nil, status: nil, call: nil))
    }
}
