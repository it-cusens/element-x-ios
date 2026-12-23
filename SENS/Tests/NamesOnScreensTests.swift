//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

/// What members read where Element shows a Matrix address.
struct NamesOnScreensTests {
    @Test("Only members with the same name show their short address in the member list")
    func memberList() async throws {
        let members: [RoomMemberProxyMock] = [.maria, .otherMaria, .ion]
        let viewModel = RoomMembersListScreenViewModel(userSession: UserSessionMock(.init()),
                                                       roomProxy: JoinedRoomProxyMock(.init(name: "", members: members)),
                                                       userIndicatorController: UserIndicatorControllerMock(),
                                                       analytics: AnalyticsServiceMock(.init()))
        let deferred = deferFulfillment(viewModel.context.$viewState) { $0.visibleJoinedMembers.count == 3 }
        try await deferred.fulfill()
        
        let state = viewModel.context.viewState
        let details = Dictionary(uniqueKeysWithValues: state.visibleJoinedMembers.map { ($0.member.id, state.sameNames.details(for: $0.member)) })
        #expect(details == ["@maria.pop:cusens.eu": "maria.pop", "@maria.pop2:cusens.eu": "maria.pop2", "@ion.pop:cusens.eu": nil])
    }
    
    @Test("A search finds people by name and address, but not everyone by the name of our server",
          arguments: [("maria", true), ("pop", true), ("@maria.pop", true), ("@maria.pop:cusens.eu", true), ("maria.pop:cu", true),
                      ("", true), ("eu", false), ("sens", false), ("ion", false)])
    func search(query: String, isFound: Bool) {
        #expect(RoomMemberDetails(withProxy: RoomMemberProxyMock.maria).matches(searchQuery: query) == isFound)
    }
    
    @Test("An invitation names the person without the server")
    func invitation() {
        let text = String(RoomInviterDetails(member: RoomMemberProxyMock.maria).attributedInviteText.characters)
        
        #expect(text.contains("Maria Pop"))
        #expect(text.contains("(maria.pop)"))
    }
    
    @Test("An invitation from another server keeps the full address")
    func invitationFromStranger() {
        let text = String(RoomInviterDetails(member: RoomMemberProxyMock.stranger).attributedInviteText.characters)
        
        #expect(text.contains("@maria.pop:example.org"))
    }
    
    @Test("A suggested mention shows the short address")
    func mentionSuggestion() {
        let suggestion = SuggestionItem(suggestionType: .user(.init(id: "@maria.pop:cusens.eu", displayName: "Maria Pop", avatarURL: nil)),
                                        range: .init(),
                                        rawSuggestionText: "")
        
        #expect(suggestion.displayName == "Maria Pop")
        #expect(suggestion.subtitle == "maria.pop")
    }
    
    @Test("A mention of someone who isn't in the room has no server, unless it's another one",
          arguments: [("@maria.pop:cusens.eu", "@maria.pop"), ("@maria.pop:example.org", "@maria.pop:example.org")])
    func mention(userID: String, text: String) {
        #expect(ShortAddress.mention(userID) == text)
    }
    
    @Test("A room that can be joined shows its address without the server")
    func joinRoom() {
        let details = JoinRoomScreenRoomDetails(name: "General",
                                                topic: nil,
                                                canonicalAlias: "#general:cusens.eu",
                                                avatar: nil,
                                                memberCount: nil,
                                                heroes: [],
                                                inviter: nil,
                                                isDirect: false,
                                                isSpace: false,
                                                childrenCount: nil,
                                                spaceVisibility: nil)
        
        #expect(JoinRoomScreenViewState(roomID: "!general:cusens.eu", roomDetails: details, mode: .joinable).subtitle == "#general")
    }
    
    @Test("A message key passed on by someone else names them without the server")
    func forwardedKey() {
        let message = TimelineItemKeyForwarder(id: "@maria.pop:cusens.eu", displayName: "Maria Pop").message
        
        #expect(message.contains("maria.pop"))
        #expect(!message.contains("cusens.eu"))
    }
    
    @Test("The button that copies the address is translated", arguments: ["en", "ro"])
    func translations(language: String) throws {
        let folder = try #require(Bundle.app.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: folder))
        
        for key in ["address_copied", "copy_address"] {
            #expect(bundle.localizedString(forKey: key, value: nil, table: "Names") != key)
        }
    }
}

private extension RoomMemberProxyMock {
    static var maria: RoomMemberProxyMock {
        .init(with: .init(userID: "@maria.pop:cusens.eu", displayName: "Maria Pop", membership: .join))
    }
    
    static var otherMaria: RoomMemberProxyMock {
        .init(with: .init(userID: "@maria.pop2:cusens.eu", displayName: "Maria Pop", membership: .join))
    }
    
    static var ion: RoomMemberProxyMock {
        .init(with: .init(userID: "@ion.pop:cusens.eu", displayName: "Ion Pop", membership: .join))
    }
    
    static var stranger: RoomMemberProxyMock {
        .init(with: .init(userID: "@maria.pop:example.org", displayName: "Maria Pop", membership: .join))
    }
}
