//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK
import Synchronization

/// Another device of the member, such as a computer. It uses the same library as the app, without a screen.
final class OtherDevice {
    private let client: Client
    private let syncService: SyncService
    private let verificationListener = VerificationListener()
    private var verification: SessionVerificationController?
    
    private init(client: Client, syncService: SyncService) {
        self.client = client
        self.syncService = syncService
    }
    
    static func signIn(_ member: Member) async throws -> OtherDevice {
        let session = try await member.newDeviceSession(name: "Computer")
        let client = try await ClientBuilder()
            .homeserverUrl(url: TestServer.homeserver.absoluteString)
            .slidingSyncVersionBuilder(versionBuilder: .stable)
            .inMemoryStore()
            .autoEnableCrossSigning(autoEnableCrossSigning: true)
            .autoEnableBackups(autoEnableBackups: true)
            .build()
        try await client.restoreSession(session: .init(accessToken: session.accessToken,
                                                       refreshToken: nil,
                                                       userId: member.userID,
                                                       deviceId: session.deviceID,
                                                       homeserverUrl: TestServer.homeserver.absoluteString,
                                                       oauthData: nil,
                                                       slidingSyncVersion: .stable))
        await client.encryption().waitForE2eeInitializationTasks()
        
        let device = try await OtherDevice(client: client, syncService: client.syncService().finish())
        await device.syncService.start()
        return device
    }
    
    /// After this, the device can't help any other one: it neither sends keys nor answers requests.
    func switchOff() async {
        await syncService.stop()
    }
    
    // MARK: - Messages
    
    func send(_ message: String, inNewEncryptedRoom name: String) async throws {
        let roomID = try await client.createRoom(request: .init(name: name, isEncrypted: true, visibility: .private, preset: .privateChat))
        let room = try await wait(for: "the new room") { try self.client.getRoom(roomId: roomID) }
        _ = try await room.sendRaw(eventType: "m.room.message", content: #"{"msgtype": "m.text", "body": "\#(message)"}"#)
    }
    
    /// Makes a recovery key and puts the keys of all messages into the backup that it opens.
    func makeRecoveryKey() async throws -> String {
        try await client.encryption().enableRecovery(waitForBackupsToUpload: true, key: nil, progressListener: IgnoredProgress())
    }
    
    // MARK: - Confirming this device
    
    var isConfirmed: Bool {
        client.encryption().verificationState() == .verified
    }
    
    /// Asks the member's other devices to confirm this one.
    func askToBeConfirmed() async throws {
        let controller = try await wait(for: "the member's identity") { try? await self.client.getSessionVerificationController() }
        controller.setDelegate(delegate: verificationListener)
        verification = controller
        // The library drops a request that reaches the app together with the news about its device. A person takes longer too.
        try await Task.sleep(for: .seconds(2))
        try await controller.requestDeviceVerification()
    }
    
    /// The names of the seven pictures that the member compares, in English.
    func pictures() async throws -> [String] {
        try await wait(for: "the pictures to compare") { self.verificationListener.pictures.withLock { $0 } }
    }
    
    /// The member says here that the pictures are the same.
    func confirmPictures() async throws {
        try await verification?.approveVerification()
    }
    
    func waitUntilConfirmed() async throws {
        _ = try await wait(for: "the other device to be confirmed") { self.isConfirmed ? true : nil }
    }
}

/// Tries until there is a value, because the library's answers depend on what the server has sent so far.
func wait<Value>(for description: String, seconds: Double = 30, _ value: () async throws -> Value?) async throws -> Value {
    let end = Date.now.addingTimeInterval(seconds)
    while Date.now < end {
        if let value = try await value() { return value }
        try await Task.sleep(for: .milliseconds(100))
    }
    throw TestFailure(description: "Waited \(Int(seconds)) seconds for \(description)")
}

struct TestFailure: LocalizedError, CustomStringConvertible {
    let description: String
    var errorDescription: String? { description }
}

private final class VerificationListener: SessionVerificationControllerDelegate {
    let pictures = Mutex<[String]?>(nil)
    
    func didReceiveVerificationData(data: SessionVerificationData) {
        guard case .emojis(let emojis, _) = data else { return }
        pictures.withLock { $0 = emojis.map { $0.description() } }
    }
    
    func didReceiveVerificationRequest(details: SessionVerificationRequestDetails) { }
    func didAcceptVerificationRequest() { }
    func didStartSasVerification() { }
    func didFail() { }
    func didCancel() { }
    func didFinish() { }
}

private final class IgnoredProgress: EnableRecoveryProgressListener {
    func onUpdate(status: EnableRecoveryProgress) { }
}
