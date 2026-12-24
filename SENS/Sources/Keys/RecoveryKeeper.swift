//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// Lets SENS keep the member's recovery key: a new phone confirms itself with it,
/// and a confirmed phone stores one when it is missing.
///
/// The same rules as Element Web's add-on (`sens-keys.js`), because both work on one vault.
/// Anything unexpected leaves Element's own screens in place.
final class RecoveryKeeper {
    /// The name by which the add-on and this app recognise the keys that SENS keeps.
    private static let keyName = "SENS"
    private static let mainKeyType = "m.secret_storage.default_key"
    private static let keyDescriptionType = "m.secret_storage.key."
    
    private let client: ClientProtocol
    let requests: MemberRequests
    private let userDefaults: UserDefaults
    private let check: StoredKeyCheck
    
    init(client: ClientProtocol, requests: MemberRequests? = nil, userDefaults: UserDefaults = .standard, check: StoredKeyCheck? = nil) {
        self.client = client
        self.requests = requests ?? MemberRequests(client: client, keyServiceURL: SENSConfiguration.keyServiceURL)
        self.userDefaults = userDefaults
        self.check = check ?? StoredKeyCheck()
    }
    
    /// Confirms a phone that has just signed in, before its first sync. Returns `false` when the member has to do it.
    static func confirm(_ client: ClientProtocol) async -> Bool {
        let userID = try? client.userId()
        if let userID { checks[userID] = nil } // From an earlier sign-in.
        do {
            return try await RecoveryKeeper(client: client, check: userID.map(Self.check(for:))).confirm()
        } catch {
            MXLog.error("[SENS] Couldn't confirm this phone: \(error)")
            return false
        }
    }
    
    /// The accounts in use, for the settings: Element hides the SDK's client behind its own types.
    private static var clients: [String: () -> ClientProtocol?] = [:]
    
    static func keeper(for userID: String) -> RecoveryKeeper? {
        clients[userID]?().map { RecoveryKeeper(client: $0, check: check(for: userID)) }
    }
    
    /// What the confirm screen shows, by the member's ID.
    private static var checks: [String: StoredKeyCheck] = [:]
    
    static func check(for userID: String) -> StoredKeyCheck {
        if let check = checks[userID] { return check }
        let check = StoredKeyCheck { keeper(for: userID) }
        checks[userID] = check
        return check
    }
    
    /// Makes sure SENS has a key, as soon as the phone is confirmed.
    static func keepKeyStored(for client: ClientProtocol) {
        let userID = try? client.userId()
        if let userID {
            clients[userID] = { [weak client] in client }
        }
        let check = userID.map(Self.check(for:))
        // Each start of the app, or of its client, may try once.
        check?.isDone = false
        check?.isConfirming = false
        Task { [weak client] in
            await client?.encryption().waitForE2eeInitializationTasks()
            var nextTry: Date? = .now
            var pause: TimeInterval = 10
            while let state = client?.encryption().verificationState(), state != .verified {
                if state == .unverified, let client, let time = nextTry, time <= .now {
                    let isDone = await RecoveryKeeper(client: client, check: check).tryStoredKey()
                    nextTry = isDone ? nil : .now + pause
                    pause = min(pause * 2, 300)
                }
                try? await Task.sleep(for: .seconds(2))
            }
            guard let client else { return } // Signed out in the meantime.
            check?.reason = nil
            check?.isConfirming = false
            
            do {
                try await RecoveryKeeper(client: client).keepKeyStored()
            } catch {
                MXLog.error("[SENS] Couldn't check the stored key: \(error)")
            }
        }
    }
    
    // MARK: - A new phone
    
    func confirm() async throws -> Bool {
        check.reason = .unreachable // For any request that fails.
        let state = try await requests.state()
        guard let keyID = state.keyId else {
            MXLog.info("[SENS] No stored key")
            check.reason = state.optedOut ? .optedOut : .noWorkingKey
            return false
        }
        // Checked before asking for the key, because the member gets an e-mail about each use.
        let vault = try await vault()
        guard vault.isComplete(for: keyID) else {
            MXLog.info("[SENS] The stored key no longer opens everything")
            check.reason = .noWorkingKey
            return false
        }
        let backup = try await requests.keyBackup()
        let backupVersion = try JSONDecoder().decode(BackupVersion.self, from: Data(backup.utf8)).version
        
        let stored = try await requests.openStoredKey()
        check.reason = .noWorkingKey // Unless it gets to the end.
        let key = try VaultKey(recoveryKey: stored.recoveryKey)
        let secrets = try DeviceSecrets(masterKey: vault.open(.masterKey, with: key, keyID: stored.keyId),
                                        userSigningKey: vault.open(.userSigningKey, with: key, keyID: stored.keyId),
                                        selfSigningKey: vault.open(.selfSigningKey, with: key, keyID: stored.keyId),
                                        backupKey: vault.open(.backupKey, with: key, keyID: stored.keyId),
                                        backupVersion: backupVersion)
        
        // Importing never creates or resets an identity. The SDK confirms the phone with it and switches the key backup on.
        let bundle = try SecretsBundleWithUserId.fromStr(userId: client.userId(), bundle: secrets.json, backupInfo: backup)
        try await client.encryption().importSecretsBundle(secretsBundle: bundle)
        MXLog.info("[SENS] This phone is confirmed")
        check.reason = nil
        return true
    }
    
    /// Confirms a phone that is already in use, because the key service couldn't be reached at sign-in. Returns `false`
    /// as long as it can't be reached. After that there is no second try, because the member gets an e-mail about each use.
    func tryStoredKey() async -> Bool {
        guard !check.isDone else { return true }
        guard !check.isRunning else { return false }
        check.isRunning = true
        defer { check.isRunning = false }
        
        do {
            let state = try await requests.state()
            // Once the first sync has run, the SDK takes a key only as if the member had typed it, so only the main one.
            guard let keyID = state.keyId, try await mainKeyID() == keyID, try await vault().isComplete(for: keyID) else {
                MXLog.info("[SENS] No stored key for this phone")
                check.isDone = true
                check.reason = state.optedOut ? .optedOut : .noWorkingKey
                return true
            }
        } catch {
            MXLog.info("[SENS] Can't reach the key service: \(error)")
            check.reason = check.reason ?? .unreachable // What was found at sign-in stays true.
            return false
        }
        
        check.isDone = true
        check.isConfirming = true
        do {
            try await client.encryption().recover(recoveryKey: requests.openStoredKey().recoveryKey)
            MXLog.info("[SENS] This phone is confirmed")
            check.reason = nil
        } catch {
            MXLog.error("[SENS] The stored key didn't confirm this phone: \(error)")
            check.reason = .noWorkingKey
            check.isConfirming = false
        }
        return true
    }
    
    /// The same when the member asks for it, unless the phone turns out to be confirmed already.
    func tryStoredKeyAgain() async {
        let encryption = client.encryption()
        await encryption.waitForE2eeInitializationTasks()
        guard encryption.verificationState() == .unverified else { return }
        _ = await tryStoredKey()
    }
    
    // MARK: - A confirmed phone
    
    func keepKeyStored() async throws {
        try await restoreMainKeyIfInterrupted()
        
        let state = try await requests.state()
        let vault = try await vault()
        guard !state.optedOut else { return try await withdraw(from: vault) }
        guard try await requests.accountData("m.org.matrix.custom.backup_disabled")["disabled"] as? Bool != true else {
            MXLog.info("[SENS] The member switched key storage off")
            return
        }
        
        let mainKeyID = try await mainKeyID()
        // A recovery key of the member's own keeps working, unless the member asked for ours instead.
        let ownKeyID = mainKeyID.flatMap { $0 != state.keyId && vault.isComplete(for: $0) && !state.makeDefault ? $0 : nil }
        
        guard let keyID = state.keyId, vault.isComplete(for: keyID) else {
            return try await storeNewKey(keeping: ownKeyID)
        }
        if ownKeyID == nil, mainKeyID != keyID {
            try await setMainKey(keyID)
            try await requests.setIsDefault(true)
            MXLog.info("[SENS] The stored key is now the member's main key")
        } else if state.isDefault != (mainKeyID == keyID) {
            try await requests.setIsDefault(mainKeyID == keyID)
        }
    }
    
    private func storeNewKey(keeping ownKeyID: String?) async throws {
        let encryption = client.encryption()
        guard [.enabled, .disabled].contains(encryption.recoveryState()) else {
            MXLog.info("[SENS] This phone doesn't have all secrets")
            return
        }
        
        // The SDK can only add a key as the main one, so the member's own key gets its place back afterwards.
        interruptedMainKeyID = ownKeyID ?? ""
        do {
            let key = SecretStorageKey()
            _ = try await encryption.enableRecovery(waitForBackupsToUpload: false, key: key, progressListener: SDKListener { _ in })
            guard let keyID = try await mainKeyID(), try await vault().isComplete(for: keyID) else { throw Failure.incompleteVault }
            
            try await requests.store(StoredKey(keyId: keyID, recoveryKey: key.toBase58()), isDefault: ownKeyID == nil)
            var description = try await requests.accountData(Self.keyDescriptionType + keyID)
            description["name"] = Self.keyName
            try await requests.setAccountData(Self.keyDescriptionType + keyID, description)
            MXLog.info("[SENS] A key is stored")
        } catch {
            try await restoreMainKeyIfInterrupted()
            throw error
        }
        if ownKeyID == nil {
            interruptedMainKeyID = nil
        } else {
            try await restoreMainKeyIfInterrupted()
        }
    }
    
    /// The member opted out: the copy SENS had must not open anything any more.
    private func withdraw(from vault: Vault) async throws {
        var keyIDs = Set<String>()
        for keyID in vault.keyIDs where try await requests.accountData(Self.keyDescriptionType + keyID)["name"] as? String == Self.keyName {
            keyIDs.insert(keyID)
        }
        guard !keyIDs.isEmpty else { return }
        
        // Element then asks the member to create a key of their own.
        if let mainKeyID = try await mainKeyID(), keyIDs.contains(mainKeyID) {
            try await setMainKey(nil)
        }
        for (secret, encrypted) in vault.encrypted {
            try await requests.setAccountData(secret.rawValue, ["encrypted": encrypted.filter { !keyIDs.contains($0.key) }])
        }
        for keyID in keyIDs {
            try await requests.setAccountData(Self.keyDescriptionType + keyID, [:])
        }
        MXLog.info("[SENS] The stored key no longer opens anything")
    }
    
    // MARK: - The main key
    
    private func mainKeyID() async throws -> String? {
        try await requests.accountData(Self.mainKeyType)["key"] as? String
    }
    
    private func setMainKey(_ keyID: String?) async throws {
        try await requests.setAccountData(Self.mainKeyType, keyID.map { ["key": $0] } ?? [:])
    }
    
    /// The main key from before a new one took its place, empty if there was none. It stays saved until SENS has the
    /// new key, so if the app is closed in between, no key that nobody knows is left as the main one.
    private var interruptedMainKeyID: String? {
        get { (try? client.userId()).flatMap { userDefaults.string(forKey: "sens.interruptedMainKeyID.\($0)") } }
        set { (try? client.userId()).map { userDefaults.set(newValue, forKey: "sens.interruptedMainKeyID.\($0)") } }
    }
    
    private func restoreMainKeyIfInterrupted() async throws {
        guard let keyID = interruptedMainKeyID else { return }
        try await setMainKey(keyID.isEmpty ? nil : keyID)
        interruptedMainKeyID = nil
    }
    
    // MARK: - The vault
    
    private enum Failure: Error { case incompleteVault }
    
    private func vault() async throws -> Vault {
        var vault = Vault()
        for secret in VaultSecret.allCases {
            vault.encrypted[secret] = try await requests.accountData(secret.rawValue)["encrypted"] as? [String: Any] ?? [:]
        }
        return vault
    }
}

/// The member's secrets as they are on the server, encrypted once for each recovery key.
private struct Vault {
    var encrypted: [VaultSecret: [String: Any]] = [:]
    
    var keyIDs: Set<String> {
        Set(encrypted.values.flatMap(\.keys))
    }
    
    func isComplete(for keyID: String) -> Bool {
        VaultSecret.allCases.allSatisfy { SealedSecret(encrypted[$0]?[keyID]) != nil }
    }
    
    func open(_ secret: VaultSecret, with key: VaultKey, keyID: String) throws -> String {
        guard let sealed = SealedSecret(encrypted[secret]?[keyID]) else { throw VaultKey.Failure.damagedSecret(secret) }
        return try key.open(sealed, as: secret)
    }
}

private struct BackupVersion: Decodable {
    let version: String
}

/// Everything a new phone needs to be confirmed and to read older messages, in the form the SDK takes it.
private struct DeviceSecrets {
    let masterKey: String
    let userSigningKey: String
    let selfSigningKey: String
    let backupKey: String
    let backupVersion: String
    
    var json: String {
        get throws {
            let content: [String: Any] = ["cross_signing": ["master_key": masterKey, "user_signing_key": userSigningKey, "self_signing_key": selfSigningKey],
                                          "backup": ["algorithm": "m.megolm_backup.v1.curve25519-aes-sha2", "key": backupKey, "backup_version": backupVersion]]
            return try String(decoding: JSONSerialization.data(withJSONObject: content), as: UTF8.self)
        }
    }
}
