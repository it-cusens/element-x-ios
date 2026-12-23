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
}
