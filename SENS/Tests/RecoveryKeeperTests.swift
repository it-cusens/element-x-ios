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

/// Runs against a stand-in for the homeserver and the key service, which only knows account data, one backup and one key.
@MainActor
@Suite(.serialized)
final class RecoveryKeeperTests {
    private let server = StandInServer()
    private let client = ClientSDKMock()
    private let encryption = EncryptionSDKMock()
    private let userDefaults = UserDefaults(suiteName: "RecoveryKeeperTests")! // swiftlint:disable:this force_unwrapping
    
    private var keeper: RecoveryKeeper {
        let requests = MemberRequests(client: client, keyServiceURL: "https://keys.example/sens-key", urlSession: server.urlSession)
        return RecoveryKeeper(client: client, requests: requests, userDefaults: userDefaults)
    }
    
    init() {
        userDefaults.removePersistentDomain(forName: "RecoveryKeeperTests")
        client.userIdReturnValue = "@ana:example.com"
        client.sessionReturnValue = Session(accessToken: "token", refreshToken: nil, userId: "@ana:example.com", deviceId: "PHONE",
                                            homeserverUrl: "https://matrix.example", oauthData: nil, slidingSyncVersion: .unstable)
        client.encryptionReturnValue = encryption
        encryption.recoveryStateReturnValue = .enabled
        encryption.backupExistsOnServerReturnValue = true
        // What the SDK does: seal the secrets with the new key and make it the main one.
        encryption.enableRecoveryWaitForBackupsToUploadKeyProgressListenerClosure = { [server] _, key, _ in
            server.addKey("NEW", asMain: true)
            return key?.toBase58() ?? ""
        }
    }
    
    // MARK: - A new phone
    
    @Test("A new phone confirms itself with the stored key")
    func confirms() async throws {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.addKey("OURS", asMain: false)
        server.addKey("OWN", asMain: true)
        
        #expect(try await keeper.confirm())
        
        #expect(encryption.importSecretsBundleSecretsBundleReceivedInvocations.count == 1)
        #expect(encryption.importSecretsBundleSecretsBundleReceivedSecretsBundle?.containsBackupKey() == true)
    }
    
    @Test("Without a stored key the member confirms the phone")
    func confirmsNothingWithoutKey() async throws {
        server.addKey("OWN", asMain: true)
        
        #expect(try await keeper.confirm() == false)
        #expect(!encryption.importSecretsBundleSecretsBundleCalled)
    }
    
    @Test("A key that no longer opens everything isn't even asked for, so no e-mail goes out")
    func outdatedKey() async throws {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.addKey("OURS", asMain: true)
        server.accountData["m.cross_signing.self_signing"] = ["encrypted": [String: Any]()]
        
        #expect(try await keeper.confirm() == false)
        #expect(!server.log.contains("POST /sens-key/open"))
    }
    
    @Test("A token that has run out is renewed once")
    func renewsToken() async throws {
        server.refusals = 1
        
        #expect(try await keeper.confirm() == false)
        #expect(encryption.backupExistsOnServerCallsCount == 1)
        
        server.refusals = 2
        await #expect(throws: MemberRequests.Failure.self) { try await keeper.confirm() }
    }
    
    @Test("A phone in use confirms itself once the key service can be reached again")
    func confirmsLater() async {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.addKey("OURS", asMain: true)
        server.failures = ["GET /sens-key/state"]
        
        #expect(await keeper.tryStoredKey() == false)
        #expect(!encryption.recoverRecoveryKeyCalled)
        
        server.failures = []
        #expect(await keeper.tryStoredKey())
        #expect(encryption.recoverRecoveryKeyReceivedInvocations == [VaultFixture.recoveryKey])
    }
    
    @Test("A phone in use can't take a stored key that isn't the main one, so no e-mail goes out")
    func leavesSecondKeyClosed() async {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.addKey("OURS", asMain: false)
        server.addKey("OWN", asMain: true)
        
        #expect(await keeper.tryStoredKey())
        #expect(!server.log.contains("POST /sens-key/open"))
    }
    
    @Test("A stored key that doesn't work is tried only once")
    func triesOnce() async {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.addKey("OURS", asMain: true)
        encryption.recoverRecoveryKeyThrowableError = MemberRequests.Failure.unexpectedAnswer
        
        #expect(await keeper.tryStoredKey())
    }
    
    // MARK: - The confirm screen
    
    @Test("A key service that can't be reached shows on the confirm screen until it answers")
    func saysThatServiceIsUnreachable() async {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.addKey("OURS", asMain: true)
        server.failures = ["GET /sens-key/state"]
        let check = StoredKeyCheck()
        let keeper = keeper(reportingTo: check)
        
        await #expect(throws: MemberRequests.Failure.self) { try await keeper.confirm() }
        #expect(check.reason == .unreachable)
        #expect(await keeper.tryStoredKey() == false)
        #expect(check.reason == .unreachable)
        
        server.failures = []
        #expect(await keeper.tryStoredKey())
        #expect(check.reason == nil)
    }
    
    @Test("The confirm screen says when SENS has no key, but not to a member who chose that", arguments: [false, true])
    func saysThatThereIsNoKey(optedOut: Bool) async throws {
        server.optedOut = optedOut
        server.addKey("OWN", asMain: true)
        
        let atSignIn = StoredKeyCheck()
        #expect(try await keeper(reportingTo: atSignIn).confirm() == false)
        #expect(atSignIn.reason == (optedOut ? .optedOut : .noWorkingKey))
        
        server.failures = ["GET /sens-key/state"]
        #expect(await keeper(reportingTo: atSignIn).tryStoredKey() == false)
        #expect(atSignIn.reason == (optedOut ? .optedOut : .noWorkingKey))
        
        server.failures = []
        let later = StoredKeyCheck()
        #expect(await keeper(reportingTo: later).tryStoredKey())
        #expect(later.reason == (optedOut ? .optedOut : .noWorkingKey))
    }
    
    @Test("A key that was opened and didn't work isn't opened again, and the confirm screen doesn't offer to")
    func opensKeyOnlyOnce() async {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.addKey("OURS", asMain: true)
        encryption.recoverRecoveryKeyThrowableError = MemberRequests.Failure.unexpectedAnswer
        let check = StoredKeyCheck()
        
        #expect(await keeper(reportingTo: check).tryStoredKey())
        #expect(check.reason == .noWorkingKey)
        #expect(!check.isConfirming)
        
        #expect(await keeper(reportingTo: check).tryStoredKey())
        #expect(server.log.count { $0 == "POST /sens-key/open" } == 1)
    }
    
    @Test("A key that didn't work at sign-in stays one that didn't work, also when the key service goes away afterwards")
    func remembersFailedKey() async {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.addKey("OURS", asMain: true)
        encryption.importSecretsBundleSecretsBundleThrowableError = MemberRequests.Failure.unexpectedAnswer
        let check = StoredKeyCheck()
        
        await #expect(throws: MemberRequests.Failure.self) { try await keeper(reportingTo: check).confirm() }
        #expect(check.reason == .noWorkingKey)
        
        server.failures = ["GET /sens-key/state"]
        #expect(await keeper(reportingTo: check).tryStoredKey() == false)
        #expect(check.reason == .noWorkingKey)
    }
    
    @Test("\"Try again\" confirms the phone, and never beside the app's own try")
    func triesAgain() async {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.addKey("OURS", asMain: true)
        encryption.verificationStateReturnValue = .unverified
        var ownKeeper: RecoveryKeeper?
        let check = StoredKeyCheck(reason: .unreachable) { ownKeeper }
        ownKeeper = keeper(reportingTo: check)
        
        async let ownTry = keeper(reportingTo: check).tryStoredKey()
        async let memberTry: Void = check.tryAgain()
        _ = await (ownTry, memberTry)
        
        #expect(check.reason == nil)
        #expect(check.isConfirming)
        #expect(!check.isTryingAgain)
        #expect(server.log.count { $0 == "POST /sens-key/open" } == 1)
        #expect(encryption.recoverRecoveryKeyReceivedInvocations == [VaultFixture.recoveryKey])
    }
    
    @Test("\"Try again\" does nothing once it's no longer offered, or once the phone is confirmed",
          arguments: [(StoredKeyCheck.Reason.noWorkingKey, VerificationState.unverified), (.optedOut, .unverified), (.unreachable, .verified)])
    func doesNotTryAgain(reason: StoredKeyCheck.Reason, state: VerificationState) async {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.addKey("OURS", asMain: true)
        encryption.verificationStateReturnValue = state
        var ownKeeper: RecoveryKeeper?
        let check = StoredKeyCheck(reason: reason) { ownKeeper }
        ownKeeper = keeper(reportingTo: check)
        
        await check.tryAgain()
        
        #expect(server.log.isEmpty)
    }
    
    @Test("The confirm screen and the app's own tries report to the same place")
    func sharesCheck() {
        #expect(RecoveryKeeper.check(for: "@ana:example.com") === RecoveryKeeper.check(for: "@ana:example.com"))
        #expect(RecoveryKeeper.check(for: "@ana:example.com") !== RecoveryKeeper.check(for: "@ion:example.com"))
    }
    
    private func keeper(reportingTo check: StoredKeyCheck) -> RecoveryKeeper {
        let requests = MemberRequests(client: client, keyServiceURL: "https://keys.example/sens-key", urlSession: server.urlSession)
        return RecoveryKeeper(client: client, requests: requests, userDefaults: userDefaults, check: check)
    }
    
    // MARK: - A confirmed phone
    
    @Test("A member without any key gets one that SENS keeps")
    func storesFirstKey() async throws {
        encryption.recoveryStateReturnValue = .disabled
        
        try await keeper.keepKeyStored()
        
        #expect(server.storedKey?.id == "NEW")
        #expect(throws: Never.self) { try VaultKey(recoveryKey: #require(self.server.storedKey?.key)) }
        #expect(server.isMain == true)
        #expect(server.mainKeyID == "NEW")
        #expect(server.accountData["m.secret_storage.key.NEW"]?["name"] as? String == "SENS")
        #expect(server.accountData["m.secret_storage.key.NEW"]?["mac"] != nil)
    }
    
    @Test("The member's own recovery key stays the main one")
    func keepsOwnKey() async throws {
        server.addKey("OWN", asMain: true)
        
        try await keeper.keepKeyStored()
        
        #expect(server.storedKey?.id == "NEW")
        #expect(server.isMain == false)
        #expect(server.mainKeyID == "OWN")
    }
    
    @Test("When storing fails, no key that nobody knows is left as the main one", arguments: ["OWN", nil])
    func storingFails(ownKeyID: String?) async {
        if let ownKeyID { server.addKey(ownKeyID, asMain: true) }
        server.failures = ["PUT /sens-key"]
        
        await #expect(throws: MemberRequests.Failure.self) { try await keeper.keepKeyStored() }
        
        #expect(server.storedKey == nil)
        #expect(server.mainKeyID == ownKeyID)
    }
    
    @Test("If the app was closed halfway, the next start puts the member's own key back")
    func interrupted() async throws {
        server.addKey("OWN", asMain: false)
        server.addKey("LOST", asMain: true)
        userDefaults.set("OWN", forKey: "sens.interruptedMainKeyID.@ana:example.com")
        
        try await keeper.keepKeyStored()
        
        #expect(server.mainKeyID == "OWN")
        #expect(server.storedKey?.id == "NEW")
        #expect(userDefaults.string(forKey: "sens.interruptedMainKeyID.@ana:example.com") == nil)
    }
    
    @Test("A stored key that works is left alone")
    func nothingToDo() async throws {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.isMain = true
        server.addKey("OURS", asMain: true)
        
        try await keeper.keepKeyStored()
        
        #expect(!server.log.contains { !$0.hasPrefix("GET") })
        #expect(!encryption.enableRecoveryWaitForBackupsToUploadKeyProgressListenerCalled)
    }
    
    @Test("The stored key becomes the main one when the member asks for it, or when the main one is gone", arguments: [true, false])
    func becomesMain(onRequest: Bool) async throws {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.addKey("OURS", asMain: false)
        if onRequest {
            server.addKey("OWN", asMain: true)
            server.makeDefault = true
        }
        
        try await keeper.keepKeyStored()
        
        #expect(server.mainKeyID == "OURS")
        #expect(server.isMain == true)
        #expect(server.storedKey?.id == "OURS")
    }
    
    @Test("A phone that doesn't have all secrets makes no key")
    func incompletePhone() async throws {
        encryption.recoveryStateReturnValue = .incomplete
        
        try await keeper.keepKeyStored()
        
        #expect(!encryption.enableRecoveryWaitForBackupsToUploadKeyProgressListenerCalled)
        #expect(server.storedKey == nil)
    }
    
    @Test("Nothing is stored for a member who switched key storage off")
    func keyStorageOff() async throws {
        server.accountData["m.org.matrix.custom.backup_disabled"] = ["disabled": true]
        
        try await keeper.keepKeyStored()
        
        #expect(server.storedKey == nil)
        #expect(!encryption.enableRecoveryWaitForBackupsToUploadKeyProgressListenerCalled)
    }
    
    @Test("After an opt-out our key opens nothing, and the member's own key still works", arguments: ["OURS", "OWN"])
    func optOut(mainKeyID: String) async throws {
        server.optedOut = true
        server.addKey("OURS", asMain: mainKeyID == "OURS", name: "SENS")
        server.addKey("OWN", asMain: mainKeyID == "OWN")
        
        try await keeper.keepKeyStored()
        
        #expect(server.keyIDs == ["OWN"])
        #expect(server.mainKeyID == (mainKeyID == "OWN" ? "OWN" : nil))
        #expect(server.accountData["m.secret_storage.key.OURS"]?.isEmpty == true)
        #expect(!encryption.enableRecoveryWaitForBackupsToUploadKeyProgressListenerCalled)
    }
    
    // MARK: - The settings
    
    @Test("Opting out in the settings leads to a key of one's own, and opting back in stores one again")
    func optsOutAndBackIn() async {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.isMain = true
        server.addKey("OURS", asMain: true, name: "SENS")
        let settings = StoredKeySettings(keeper: keeper)
        
        await settings.load()
        #expect(settings.status == .kept(isMain: true))
        #expect(settings.replacesElementsSettings)
        
        await settings.showKey()
        #expect(settings.recoveryKey == VaultFixture.recoveryKey)
        
        await settings.choose(.optOut)
        #expect(settings.status == .optedOut)
        #expect(settings.recoveryKey == nil)
        #expect(settings.needsOwnKey)
        #expect(server.keyIDs.isEmpty)
        
        await settings.choose(.optIn)
        #expect(settings.status == .kept(isMain: true))
        #expect(settings.uses.map(\.action) == ["viewed", "opted_out", "opted_in", "stored"])
        #expect(!settings.hasFailed)
    }
    
    @Test("A member who lost their own key gets the stored one as the main one")
    func replacesLostKey() async {
        server.storedKey = ("OURS", VaultFixture.recoveryKey)
        server.addKey("OURS", asMain: false, name: "SENS")
        server.addKey("OWN", asMain: true)
        let settings = StoredKeySettings(keeper: keeper)
        
        await settings.load()
        #expect(settings.status == .kept(isMain: false))
        #expect(!settings.replacesElementsSettings)
        
        await settings.choose(.makeDefault)
        #expect(settings.status == .kept(isMain: true))
        #expect(server.mainKeyID == "OURS")
    }
    
    @Test("When the key service is down, Element's own settings stay")
    func settingsWithoutService() async {
        server.failures = ["GET /sens-key/state", "POST /sens-key/choice"]
        let settings = StoredKeySettings(keeper: keeper)
        
        await settings.load()
        #expect(settings.status == .unreachable)
        #expect(!settings.replacesElementsSettings)
        
        await settings.choose(.optOut)
        #expect(settings.hasFailed)
        #expect(!settings.needsOwnKey)
    }
}

// MARK: - The stand-in

private final nonisolated class StandInServer: @unchecked Sendable {
    var accountData: [String: [String: Any]] = [:]
    var storedKey: (id: String, key: String)?
    var isMain = false
    var makeDefault = false
    var optedOut = false
    /// How many requests are still answered as if the token had run out.
    var refusals = 0
    /// Requests that fail, as "METHOD path".
    var failures: Set<String> = []
    private(set) var log: [String] = []
    private var uses: [String] = []
    
    let urlSession: URLSession
    
    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StandInProtocol.self]
        urlSession = URLSession(configuration: configuration)
        StandInProtocol.server = self
    }
    
    var mainKeyID: String? {
        accountData["m.secret_storage.default_key"]?["key"] as? String
    }
    
    var keyIDs: Set<String> {
        Set(VaultSecret.allCases.flatMap { encrypted($0).keys })
    }
    
    func addKey(_ keyID: String, asMain: Bool, name: String? = nil) {
        for secret in VaultSecret.allCases {
            accountData[secret.rawValue] = ["encrypted": encrypted(secret).merging([keyID: VaultFixture.sealed[secret] ?? [:]]) { $1 }]
        }
        var description: [String: Any] = ["algorithm": "m.secret_storage.v1.aes-hmac-sha2", "iv": "iv", "mac": "mac"]
        description["name"] = name
        accountData["m.secret_storage.key.\(keyID)"] = description
        if asMain { accountData["m.secret_storage.default_key"] = ["key": keyID] }
    }
    
    func answer(_ method: String, _ path: String, body: [String: Any]) -> (Int, Any) {
        log.append("\(method) \(path)")
        if refusals > 0 {
            refusals -= 1
            return (401, [:])
        }
        if failures.contains("\(method) \(path)") { return (502, [:]) }
        
        switch (method, path) {
        case ("GET", "/sens-key/state"):
            return (200, ["optedOut": optedOut, "keyId": storedKey?.id ?? NSNull(), "makeDefault": makeDefault, "isDefault": isMain])
        case ("POST", "/sens-key/open"):
            guard let storedKey else { return (404, [:]) }
            return (200, ["keyId": storedKey.id, "recoveryKey": storedKey.key])
        case ("PUT", "/sens-key"):
            guard let keyID = body["keyId"] as? String, let key = body["recoveryKey"] as? String, let isDefault = body["isDefault"] as? Bool else { return (400, [:]) }
            storedKey = (keyID, key)
            isMain = isDefault
            uses.append("stored")
            return (204, [:])
        case ("POST", "/sens-key/show"):
            guard let storedKey else { return (404, [:]) }
            uses.append("viewed")
            return (200, ["recoveryKey": storedKey.key])
        case ("GET", "/sens-key/uses"):
            return (200, uses.map { ["at": "2026-12-23T19:00:00+00:00", "action": $0] })
        case ("POST", "/sens-key/choice"):
            switch body["choice"] as? String {
            case "opt_out": (optedOut, storedKey, isMain) = (true, nil, false); uses.append("opted_out")
            case "opt_in": optedOut = false; uses.append("opted_in")
            case "make_default": makeDefault = true
            default: return (400, [:])
            }
            return (204, [:])
        case ("POST", "/sens-key/default"):
            guard let isDefault = body["isDefault"] as? Bool else { return (400, [:]) }
            isMain = isDefault
            return (204, [:])
        case ("GET", "/_matrix/client/v3/room_keys/version"):
            return (200, ["algorithm": "m.megolm_backup.v1.curve25519-aes-sha2",
                          "auth_data": ["public_key": VaultFixture.publicBackupKey, "signatures": [String: Any]()],
                          "count": 1, "etag": "1", "version": "1"])
        default:
            guard let type = path.split(separator: "/account_data/").last.map(String.init), path.hasPrefix("/_matrix/client/v3/user/@ana:example.com/") else { return (400, [:]) }
            if method == "PUT" { accountData[type] = body }
            return accountData[type].map { (200, $0) } ?? (404, [:])
        }
    }
    
    private func encrypted(_ secret: VaultSecret) -> [String: Any] {
        accountData[secret.rawValue]?["encrypted"] as? [String: Any] ?? [:]
    }
}

private final nonisolated class StandInProtocol: URLProtocol {
    nonisolated(unsafe) static var server: StandInServer?
    
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { }
    
    override func startLoading() {
        guard let url = request.url, let method = request.httpMethod, let server = Self.server else { return }
        let body = (try? JSONSerialization.jsonObject(with: sentBody)) as? [String: Any] ?? [:]
        let (status, content) = server.answer(method, url.path(percentEncoded: false), body: body)
        
        // swiftlint:disable:next force_unwrapping
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        if status != 204, let data = try? JSONSerialization.data(withJSONObject: content) { client?.urlProtocol(self, didLoad: data) }
        client?.urlProtocolDidFinishLoading(self)
    }
    
    /// The body arrives here as a stream.
    private var sentBody: Data {
        guard let stream = request.httpBodyStream else { return request.httpBody ?? Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            data.append(contentsOf: buffer.prefix(count))
        }
        return data
    }
}
