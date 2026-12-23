//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// Finds out if the member signed in on a new device while this phone didn't sync, so that the device's request to be
/// confirmed isn't lost.
///
/// After a pause, the news about the device and its request come in the same answer. The SDK looks at the request first
/// and drops it, because it doesn't know the device yet. A sync that starts afresh asks for all devices before that.
final class NewDeviceCheck {
    private let client: ClientProtocol
    private let requests: MemberRequests
    private let userDefaults: UserDefaults
    private let timeout: Duration
    
    /// Not set when the app opens, because its first sync starts afresh anyway.
    private var hasPaused = false
    
    init(client: ClientProtocol, requests: MemberRequests? = nil, userDefaults: UserDefaults = .standard, timeout: Duration = .seconds(3)) {
        self.client = client
        self.requests = requests ?? MemberRequests(client: client, keyServiceURL: SENSConfiguration.keyServiceURL)
        self.userDefaults = userDefaults
        self.timeout = timeout
    }
    
    /// Tells the check that the sync has stopped, so it looks once before the next start.
    func syncDidStop() {
        hasPaused = true
    }
    
    /// Whether the next sync has to start afresh. That takes longer, so only when there is a new device to confirm.
    ///
    /// Asks the server once after each pause, and not at all otherwise. Without an answer the sync goes on as usual.
    func needsFreshSync() async -> Bool {
        guard hasPaused else { return false }
        hasPaused = false
        
        do {
            let session = try client.session()
            let userID = session.userId
            let waitingDevices = try await ExpiringTaskRunner { [requests] in
                try await requests.waitingDevices(of: userID)
            }
            .run(timeout: timeout)
            .subtracting([session.deviceId])
            
            // Saved, because many members have an old device that they never confirmed.
            let key = "sens.waitingDevices.\(userID)"
            let newDevices = waitingDevices.subtracting(userDefaults.stringArray(forKey: key) ?? [])
            userDefaults.set(waitingDevices.sorted(), forKey: key)
            
            MXLog.info("[SENS] New devices to confirm: \(newDevices.sorted())")
            return !newDevices.isEmpty
        } catch {
            MXLog.info("[SENS] Couldn't look for new devices: \(error)")
            return false
        }
    }
}

extension MemberRequests {
    /// The member's devices that nobody has confirmed yet.
    func waitingDevices(of userID: String) async throws -> Set<String> {
        let url = try homeserverURL.appending(path: "_matrix/client/v3/keys/query")
        let answer = try await send("POST", url, body: ["device_keys": [userID: [String]()]])
        return try JSONDecoder().decode(DeviceKeys.self, from: answer).waitingDevices(of: userID)
    }
}

/// The part of the server's answer about devices that tells which ones are confirmed.
struct DeviceKeys: Decodable {
    struct Device: Decodable {
        let signatures: [String: [String: String]]?
    }
    
    struct SelfSigningKey: Decodable {
        let keys: [String: String]
    }
    
    let devices: [String: [String: Device]]
    let selfSigningKeys: [String: SelfSigningKey]?
    
    private enum CodingKeys: String, CodingKey {
        case devices = "device_keys"
        case selfSigningKeys = "self_signing_keys"
    }
    
    /// A device is confirmed once the member's own key has signed it. Without such a key there is nothing to confirm with.
    func waitingDevices(of userID: String) -> Set<String> {
        guard let keyIDs = selfSigningKeys?[userID]?.keys.keys, !keyIDs.isEmpty else { return [] }
        
        let waiting = devices[userID]?.filter { _, device in
            guard let signatures = device.signatures?[userID] else { return true }
            return !keyIDs.contains { signatures[$0] != nil }
        }
        return Set((waiting ?? [:]).keys)
    }
}
