//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing

struct HiddenLeavesTests {
    @Test("Members who leave by themselves don't show", arguments: [MembershipChange.left, .invitationRejected, .knockRetracted])
    func leaving(change: MembershipChange) {
        let items = [date("day"), message("before"), member(change), message("after")]
        #expect(ids(items.withoutLeaves) == ["day", "before", "after"])
    }
    
    @Test("What somebody else did to a member still shows",
          arguments: [MembershipChange.invited, .kicked, .banned, .kickedAndBanned, .unbanned, .invitationRevoked, .knocked, .knockDenied])
    func others(change: MembershipChange) {
        let items = [date("day"), member(change), message("after")]
        #expect(ids(items.withoutLeaves) == ["day", "member", "after"])
    }
    
    @Test("A day on which members only left has no date")
    func emptyDays() {
        let items = [date("monday"), message("first"),
                     date("tuesday"), member(.left),
                     date("wednesday"), message("second"),
                     date("thursday"), member(.left), member(.left)]
        #expect(ids(items.withoutLeaves) == ["monday", "first", "wednesday", "second"])
    }
    
    @Test("The line for new messages stays in its place, and is last when members only left after it")
    func newMessagesLine() {
        let items = [date("monday"), message("read"), .virtual(.readMarker, uniqueID: .init("new")), date("tuesday"), member(.left)]
        #expect(ids(items.withoutLeaves) == ["monday", "read", "new"])
    }
    
    // MARK: - Helpers
    
    private func date(_ id: String) -> TimelineItemProxy {
        .virtual(.dateDivider(ts: 0), uniqueID: .init(id))
    }
    
    private func message(_ id: String) -> TimelineItemProxy {
        .event(.init(item: .mockMessage, uniqueID: .init(id)))
    }
    
    private func member(_ change: MembershipChange) -> TimelineItemProxy {
        let content = TimelineItemContent.roomMembership(userId: "@maria:cusens.eu", userDisplayName: "Maria", change: change, reason: nil)
        return .event(.init(item: EventTimelineItem(configuration: .init(content: content)), uniqueID: .init("member")))
    }
    
    private func ids(_ items: [TimelineItemProxy]) -> [String] {
        items.compactMap { item in
            switch item {
            case .event(let event): event.id.uniqueID.value
            case .virtual(_, let uniqueID): uniqueID.value
            case .unknown: nil
            }
        }
    }
}
