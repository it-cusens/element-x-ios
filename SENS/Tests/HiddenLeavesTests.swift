//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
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
    
    @Test("When everything is read up to a member who left, the message before counts")
    func readUpToLeave() {
        let items = [message("first"), message("second"), member(.kicked, id: "kicked"), member(.left, id: "left")]
        #expect(items.shownReadEventID(for: "$left") == "$second")
        #expect(items.shownReadEventID(for: "$kicked") == "$kicked")
        #expect(items.shownReadEventID(for: "$first") == "$first")
        #expect(items.shownReadEventID(for: "$notLoaded") == "$notLoaded")
        #expect(items.shownReadEventID(for: nil) == nil)
        #expect([member(.left, id: "left")].shownReadEventID(for: "$left") == nil)
    }
    
    @Test("The read event changes when the leave is loaded after it was announced")
    @MainActor
    func readUpToLeaveLoadedLater() {
        let paginationState = TimelinePaginationState(backward: .idle, forward: .endReached)
        let updates = CurrentValueSubject<([TimelineItemProxy], TimelinePaginationState), Never>(([], paginationState))
        let provider = TimelineItemProviderMock()
        provider.kind = .live
        provider.paginationState = paginationState
        provider.updatePublisher = updates.eraseToAnyPublisher()
        let timeline = TimelineProxyMock(.init(timelineItemProvider: provider))
        timeline.fullyReadEventID = "$left"
        
        let factory = RoomTimelineItemFactory(userID: "@ana:cusens.eu",
                                              attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock),
                                              stateEventStringBuilder: RoomStateEventStringBuilder(userID: "@ana:cusens.eu"))
        let controller = TimelineController(roomProxy: JoinedRoomProxyMock(.init()),
                                            timelineProxy: timeline,
                                            initialFocussedEventID: nil,
                                            timelineItemFactory: factory,
                                            mediaProvider: MediaProviderMock(.init()),
                                            userSettings: .mock())
        #expect(controller.fullyReadEventID == "$left")
        
        var received = [String?]()
        let cancellable = controller.callbacks.sink { callback in
            if case .fullyReadEventID(let eventID) = callback { received.append(eventID) }
        }
        let items = [message("read"), member(.left, id: "left")]
        provider.itemProxies = items
        updates.send((items, paginationState))
        cancellable.cancel()
        
        #expect(received == ["$read"])
        #expect(controller.fullyReadEventID == "$read")
    }
    
    // MARK: - Helpers
    
    private func date(_ id: String) -> TimelineItemProxy {
        .virtual(.dateDivider(ts: 0), uniqueID: .init(id))
    }
    
    private func message(_ id: String) -> TimelineItemProxy {
        .event(.init(item: EventTimelineItem(configuration: .init(eventID: "$" + id)), uniqueID: .init(id)))
    }
    
    private func member(_ change: MembershipChange, id: String = "member") -> TimelineItemProxy {
        let content = TimelineItemContent.roomMembership(userId: "@maria:cusens.eu", userDisplayName: "Maria", change: change, reason: nil)
        return .event(.init(item: EventTimelineItem(configuration: .init(eventID: "$" + id, content: content)), uniqueID: .init(id)))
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
