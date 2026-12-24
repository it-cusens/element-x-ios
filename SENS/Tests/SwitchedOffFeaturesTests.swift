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
}
