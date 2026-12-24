//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import Observation

/// Why the key that SENS keeps hasn't confirmed this phone, for the member on the confirm screen.
@Observable
final class StoredKeyCheck {
    enum Reason {
        /// The app tries again by itself.
        case unreachable
        /// SENS has no key for the member, or it didn't work.
        case noWorkingKey
        /// The member chose to keep the key themselves.
        case optedOut
    }
    
    /// `nil` until something is known, and once the phone is confirmed.
    var reason: Reason?
    private(set) var isTryingAgain = false
    
    /// Keeps the member's try and the app's own apart, because the member gets an e-mail about each use of the key.
    @ObservationIgnored var isRunning = false
    /// There's no key to try, or it was tried.
    @ObservationIgnored var isDone = false
    /// The stored key is confirming the phone, so there's nothing left to reset.
    @ObservationIgnored var isConfirming = false
    
    private let keeper: () -> RecoveryKeeper?
    
    init(reason: Reason? = nil, keeper: @escaping () -> RecoveryKeeper? = { nil }) {
        self.reason = reason
        self.keeper = keeper
    }
    
    /// Asks the key service again, for a member who doesn't want to wait for the app's next try.
    func tryAgain() async {
        guard reason == .unreachable, !isTryingAgain else { return }
        isTryingAgain = true
        defer { isTryingAgain = false }
        
        async let pause: Void? = try? Task.sleep(for: .seconds(1)) // The answer can come too fast to be noticed.
        await keeper()?.tryStoredKeyAgain()
        _ = await pause
    }
}
