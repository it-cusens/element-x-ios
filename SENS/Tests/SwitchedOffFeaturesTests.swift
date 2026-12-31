//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Testing

struct SwitchedOffFeaturesTests {
    private let settings = AppSettings.volatile()
    
    // If an Element release switches one of these on, first check the reasons in CHANGES_SENS.md.
    @Test("Element's features that don't work for all members yet stay off")
    func notReady() {
        #expect(!settings.galleryEnabled)
        #expect(!settings.knockingEnabled)
    }
    
    @Test("Threads are on for everyone")
    func threads() {
        #expect(settings.threadsEnabled)
    }
    
    @Test("Everyone has the filter for mentions, and the one for invitations stands first while there are any")
    func filters() {
        #expect(settings.prominentInvitesFilterEnabled)
        
        var state = RoomListFiltersState(hasInvites: false, userSettings: .mock())
        #expect(state.availableFilters == [.unreads, .mentions, .favourites, .people, .rooms])
        
        state.hasInvites = true
        #expect(state.availableFilters == [.invites, .unreads, .mentions, .favourites, .people, .rooms])
    }
    
    @Test("Once the last invitation is answered, all conversations show again. Other filters stay on")
    func lastInvitation() {
        var state = RoomListFiltersState(hasInvites: true, userSettings: .mock())
        state.activateFilter(.invites)
        #expect(state.activeFilters == [.invites])
        
        state.hasInvites = false
        #expect(!state.isFiltering)
        
        state.activateFilter(.unreads)
        state.hasInvites = true
        state.hasInvites = false
        #expect(state.activeFilters == [.unreads])
    }
}
