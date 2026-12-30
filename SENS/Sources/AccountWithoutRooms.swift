//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
import Foundation

extension StaticRoomSummaryProviderProtocol {
    /// Returns once the first rooms are there, or once it's clear that there are none.
    ///
    /// Element looks for that only when the list changes. In an account without rooms it doesn't, so the app didn't set up its
    /// other lists, and a link to a room showed "Loading" until the app was started again (element-x-ios, issue 6720). This can
    /// go once Element's own repair is in a release.
    /// - Parameter patience: How long rooms that the server has counted may take to show.
    func waitForRooms(patience: DispatchQueue.SchedulerTimeType.Stride = .seconds(5)) async {
        // The server counts spaces too, but the list leaves them out. With only a space in the account, no room ever shows.
        let isOverdue = statePublisher
            .filter(\.isLoaded)
            .delay(for: patience, scheduler: DispatchQueue.main)
            .map { _ in true }
            .prepend(false)
        
        // `first` keeps its value until the loop asks for it, on another thread. So no closure may follow it: it would run on that
        // thread, and Swift stops an app for that.
        let isReady = roomListPublisher
            .combineLatest(statePublisher, isOverdue)
            .first { rooms, state, isOverdue in !rooms.isEmpty || state.totalNumberOfRooms == 0 || isOverdue }
        for await _ in isReady.values { return }
    }
}
