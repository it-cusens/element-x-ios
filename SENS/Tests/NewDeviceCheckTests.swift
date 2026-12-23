//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing

/// Runs against a stand-in for the homeserver that only knows the member's devices.
@Suite(.serialized)
final class NewDeviceCheckTests {
    private let client = ClientSDKMock()
    private let userDefaults = UserDefaults(suiteName: "NewDeviceCheckTests")! // swiftlint:disable:this force_unwrapping
    private var check: NewDeviceCheck
    
    init() {
        userDefaults.removePersistentDomain(forName: "NewDeviceCheckTests")
        client.sessionReturnValue = Session(accessToken: "token", refreshToken: nil, userId: "@ana:example.com", deviceId: "PHONE",
                                            homeserverUrl: "https://matrix.example", oauthData: nil, slidingSyncVersion: .unstable)
        
        DevicesProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DevicesProtocol.self]
        let requests = MemberRequests(client: client, keyServiceURL: "https://keys.example/sens-key", urlSession: URLSession(configuration: configuration))
        check = NewDeviceCheck(client: client, requests: requests, userDefaults: userDefaults, timeout: .milliseconds(500))
    }
    
    isolated deinit {
        userDefaults.removePersistentDomain(forName: "NewDeviceCheckTests")
    }
    
    @Test("Opening the app asks the server nothing, because the first sync starts afresh anyway")
    func appLaunch() async {
        DevicesProtocol.devices = ["PHONE": true, "LAPTOP": false]
        
        #expect(await check.needsFreshSync() == false)
        #expect(DevicesProtocol.requests.isEmpty)
    }
    
    @Test("A new device makes the next sync start afresh once, with one request per pause")
    func newDevice() async {
        DevicesProtocol.devices = ["PHONE": true, "TABLET": true]
        check.syncDidStop()
        #expect(await check.needsFreshSync() == false)
        
        DevicesProtocol.devices["LAPTOP"] = false
        check.syncDidStop()
        #expect(await check.needsFreshSync())
        #expect(await check.needsFreshSync() == false)
        #expect(DevicesProtocol.requests == Array(repeating: "POST /_matrix/client/v3/keys/query", count: 2))
        
        // The phone knows the laptop now, so its requests arrive without a fresh start.
        check.syncDidStop()
        #expect(await check.needsFreshSync() == false)
        
        DevicesProtocol.devices["BROWSER"] = false
        check.syncDidStop()
        #expect(await check.needsFreshSync())
    }
    
    @Test("A device that nobody confirmed for months doesn't count as new when the app is opened again")
    func oldUnconfirmedDevice() async {
        DevicesProtocol.devices = ["PHONE": true, "OLD": false]
        userDefaults.set(["OLD"], forKey: "sens.waitingDevices.@ana:example.com")
        check.syncDidStop()
        
        #expect(await check.needsFreshSync() == false)
        #expect(DevicesProtocol.requests.count == 1)
    }
    
    @Test("This phone itself isn't a device to confirm")
    func unconfirmedPhone() async {
        DevicesProtocol.devices = ["PHONE": false, "TABLET": true]
        check.syncDidStop()
        
        #expect(await check.needsFreshSync() == false)
        #expect(DevicesProtocol.requests.count == 1)
    }
    
    @Test("Without a digital identity there is nothing to confirm devices with")
    func noIdentity() async {
        DevicesProtocol.devices = ["PHONE": false, "LAPTOP": false]
        DevicesProtocol.hasIdentity = false
        check.syncDidStop()
        
        #expect(await check.needsFreshSync() == false)
        #expect(DevicesProtocol.requests.count == 1)
    }
    
    @Test("A server that fails or doesn't answer in time doesn't hold up the sync", arguments: [DevicesProtocol.Trouble.error, .silence])
    func serverTrouble(trouble: DevicesProtocol.Trouble) async {
        DevicesProtocol.devices = ["PHONE": true, "LAPTOP": false]
        DevicesProtocol.trouble = trouble
        check.syncDidStop()
        
        let start = ContinuousClock.now
        #expect(await check.needsFreshSync() == false)
        #expect(start.duration(to: .now) < .seconds(5))
        
        // The laptop still counts as new the next time.
        DevicesProtocol.trouble = nil
        check.syncDidStop()
        #expect(await check.needsFreshSync())
    }
}

// MARK: - The stand-in

final nonisolated class DevicesProtocol: URLProtocol {
    enum Trouble { case error, silence }
    
    /// Each device, and whether it's confirmed.
    nonisolated(unsafe) static var devices: [String: Bool] = [:]
    nonisolated(unsafe) static var hasIdentity = true
    nonisolated(unsafe) static var trouble: Trouble?
    nonisolated(unsafe) static var requests: [String] = []
    
    static func reset() {
        (devices, hasIdentity, trouble, requests) = ([:], true, nil, [])
    }
    
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { }
    
    override func startLoading() {
        guard let url = request.url, let method = request.httpMethod, Self.trouble != .silence else { return }
        Self.requests.append("\(method) \(url.path(percentEncoded: false))")
        
        let status = Self.trouble == .error ? 502 : 200
        // swiftlint:disable:next force_unwrapping
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        if let data = try? JSONSerialization.data(withJSONObject: Self.answer) { client?.urlProtocol(self, didLoad: data) }
        client?.urlProtocolDidFinishLoading(self)
    }
    
    /// What Synapse 1.167.1 answers, without the parts that nobody reads.
    private static var answer: [String: Any] {
        let devices = devices.mapValues { isConfirmed in
            let signatures = isConfirmed ? ["ed25519:DEVICE": "c2lnbmF0dXJl", "ed25519:SELF": "c2lnbmF0dXJl"] : ["ed25519:DEVICE": "c2lnbmF0dXJl"]
            return ["algorithms": ["m.olm.v1.curve25519-aes-sha2"], "signatures": ["@ana:example.com": signatures], "unsigned": [String: String]()]
        }
        var answer: [String: Any] = ["device_keys": ["@ana:example.com": devices], "failures": [String: String]()]
        if hasIdentity {
            answer["self_signing_keys"] = ["@ana:example.com": ["keys": ["ed25519:SELF": "SELF"], "usage": ["self_signing"], "user_id": "@ana:example.com"]]
        }
        return answer
    }
}
