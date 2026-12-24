//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK
import Observation

/// The offices that people hold in SENS, for the places that show their names.
///
/// They stay in memory only, and go away when the server can't be asked for an hour: no office is better than an old one.
@Observable
final class Roles {
    static let shared = Roles()
    
    private static let longestAge: TimeInterval = 60 * 60
    
    /// The names of the offices by the person's ID, the highest office first.
    var byPerson: [String: [String]] = [:]
    
    /// The names and pictures of the people that a search finds by their office.
    @ObservationIgnored let profiles = MemberProfiles()
    
    /// `nil` once the member has signed out.
    var requests: MemberRequests? {
        client.map { MemberRequests(client: $0, keyServiceURL: SENSConfiguration.keyServiceURL, urlSession: urlSession) }
    }
    
    @ObservationIgnored private weak var client: ClientProtocol?
    @ObservationIgnored private var urlSession = URLSession.shared
    @ObservationIgnored private var updatedAt = Date.distantPast
    @ObservationIgnored private var updates: Task<Void, Never>?
    private let updateInterval: Duration
    private let retryInterval: Duration
    
    init(updateInterval: Duration = .seconds(15 * 60), retryInterval: Duration = .seconds(60)) {
        self.updateInterval = updateInterval
        self.retryInterval = retryInterval
    }
    
    func of(_ userID: String) -> [String] {
        byPerson[userID] ?? []
    }
    
    /// Starts with the account that is in use now, until the next call or until the member signs out.
    ///
    /// The pauses go on while the app is closed, so an app that comes back after a while asks at once.
    func keepUpdated(for client: ClientProtocol, urlSession: URLSession = .shared) {
        updates?.cancel()
        self.client = client
        self.urlSession = urlSession
        byPerson = [:]
        profiles.forget()
        updates = Task {
            while !Task.isCancelled, let isUpdated = await update() {
                try? await Task.sleep(for: isUpdated ? updateInterval : retryInterval)
            }
        }
    }
    
    /// Returns whether the server answered.
    @discardableResult
    func update(with requests: MemberRequests, now: Date = .now) async -> Bool {
        do {
            let current = try await requests.roles(now: now)
            guard !Task.isCancelled else { return false } // The answer is for the account before.
            updatedAt = now
            show(current)
            return true
        } catch {
            guard !Task.isCancelled else { return false }
            MXLog.warning("[SENS] Couldn't load the offices: \(error)")
            if now.timeIntervalSince(updatedAt) > Self.longestAge { show([:]) }
            return false
        }
    }
    
    // MARK: - Private
    
    /// Returns `nil` once the member has signed out.
    private func update() async -> Bool? {
        guard let requests else {
            show([:])
            return nil
        }
        return await update(with: requests)
    }
    
    /// Every name on the screen is drawn again after a change, so not when nothing changed.
    private func show(_ current: [String: [String]]) {
        guard byPerson != current else { return }
        byPerson = current
        profiles.forget()
    }
}
