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

struct SearchServiceProxyTests {
    @Test("The index of all conversations gets the words in a form that it finds, and nothing when there are no words")
    func query() async throws {
        let searchService = SearchServiceSDKMock(.init())
        searchService.subscribeToResultsListenerReturnValue = TaskHandleSDKMock()
        let factory = RoomTimelineItemFactory(userID: "@ana:example.com",
                                              attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock),
                                              stateEventStringBuilder: RoomStateEventStringBuilder(userID: "@ana:example.com"))
        let proxy = SearchServiceProxy(searchService: searchService, timelineItemFactory: factory)
        
        try await proxy.setQuery("Cluj").get()
        try await proxy.setQuery("👍").get()
        
        let indexQuery = try #require(MessageSearch("Cluj").indexQuery)
        #expect(searchService.setQueryQueryReceivedInvocations == [indexQuery, ""])
    }
}
