//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import Observation

/// The key that SENS keeps, as the member sees and controls it in the settings.
@Observable
final class StoredKeySettings {
    enum Status: Equatable {
        case loading
        case unreachable
        /// The app stores a key by itself, soon after the phone is confirmed.
        case notYet
        /// Not the main one if the member also has a recovery key of their own.
        case kept(isMain: Bool)
        case optedOut
    }
    
    private(set) var status = Status.loading
    private(set) var uses: [KeyUse] = []
    private(set) var recoveryKey: String?
    private(set) var isBusy = false
    /// The member opted out and has no other key, so the next step is to create one.
    var needsOwnKey = false
    var hasFailed = false
    
    private let keeper: RecoveryKeeper
    
    init(keeper: RecoveryKeeper) {
        self.keeper = keeper
    }
    
    /// While SENS keeps the main key, Element's own key settings would only get in its way.
    var replacesElementsSettings: Bool {
        [.loading, .kept(isMain: true)].contains(status)
    }
    
    func load() async {
        do {
            try await refresh()
        } catch {
            MXLog.info("[SENS] Can't reach the key service: \(error)")
            status = .unreachable
        }
    }
    
    func showKey() async {
        await perform { self.recoveryKey = try await self.keeper.requests.showStoredKey() }
    }
    
    func hideKey() {
        recoveryKey = nil
    }
    
    func choose(_ choice: KeyChoice) async {
        let hadNoOtherKey = status != .kept(isMain: false)
        await perform {
            self.hideKey()
            try await self.keeper.requests.choose(choice)
            // Changes the member's vault to match the choice.
            try await self.keeper.keepKeyStored()
            self.needsOwnKey = choice == .optOut && hadNoOtherKey
        }
    }
    
    private func perform(_ work: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await work()
        } catch {
            MXLog.error("[SENS] The key settings failed: \(error)")
            hasFailed = true
        }
        try? await refresh()
    }
    
    private func refresh() async throws {
        let state = try await keeper.requests.state()
        uses = try await keeper.requests.uses()
        status = if state.optedOut {
            .optedOut
        } else if state.keyId == nil {
            .notYet
        } else {
            .kept(isMain: state.isDefault)
        }
    }
}
