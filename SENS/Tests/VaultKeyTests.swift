//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

/// Made-up secrets, sealed by Element Web's add-on, so both sides are known to understand each other.
nonisolated enum VaultFixture {
    static let recoveryKey = "EsT6 pH3V 8ETE vZRR m5se ud18 jUMM YFe1 a2tU mKNH 26cP divb"
    static let publicBackupKey = "11wl6180nGK7FbzoubymLkI49L320wySnSvx2GlXKUU"
    
    static let secrets: [VaultSecret: String] = [
        .masterKey: "YsZqel3XDDFGYYBjw0TlMebUtZ43mAhEPOlis6vWPFo",
        .selfSigningKey: "BDpxh3TFcr2KJa2+sb/NXAJWrhHOz5+cP5JdDlK+r4k",
        .userSigningKey: "C/6TXnDDIcfKOvx1zg0MovmLVCLgCLsxwAxtfx8cCtY",
        .backupKey: "ewke0d1wALkk0hfLKGpq79+6hRL+ljjRZMaFNuAuYwM"
    ]
    
    static let sealed: [VaultSecret: [String: String]] = [
        .masterKey: ["iv": "+L3g35P/AlZwaRTs8W7qHA==",
                     "ciphertext": "FZlslKVodeTaZGM3T/eeRXbaqpl2/ZL11TB7qaWYHI/LRsgiDtRAZhAWUQ==",
                     "mac": "0ceArVYCjfkD133SL/BC05+hX06VPwbRjIQKD31CfQk="],
        .selfSigningKey: ["iv": "s/r5nN2vpBUQsr3dSJIBeA==",
                          "ciphertext": "Q2nD8X2iaQ+8PKkFN2WJ/UyI8kmLWtawdumYNc/5JctqzvYFAjhjFQm4eA==",
                          "mac": "WKcqQJ3W9Cu1tRIs/nTxcMWd6cwq5m879X73yyKJV2E="],
        .userSigningKey: ["iv": "bUGHQQW++d9D983csxcbKQ==",
                          "ciphertext": "SnfewEsx/Ue8SXLxMC5sB3aRg6+ZKgZF6QKuwwFUsL+ZRJaDBV3faJWMnw==",
                          "mac": "mYLr5w8wS/1AVFNDxBClWw1XEhXPV40vdtIaDwji/O8="],
        .backupKey: ["iv": "2tU3HCdOFhMzYHsw4TfA/Q==",
                     "ciphertext": "WBjeW6tog7ZnJmLOMafJocWsmmMieW5uKeNJZMKxCkSIv/y2sLGaAEQRXg==",
                     "mac": "M3/37wQYE5UJmk2EknzIwfsH7L/LAvuXndDKHwElEIM="]
    ]
}

@MainActor
struct VaultKeyTests {
    @Test("Opens every secret that Element Web's add-on sealed", arguments: VaultSecret.allCases)
    func opensSecrets(secret: VaultSecret) throws {
        let key = try VaultKey(recoveryKey: VaultFixture.recoveryKey)
        let sealed = try #require(SealedSecret(VaultFixture.sealed[secret]))
        
        #expect(try key.open(sealed, as: secret) == VaultFixture.secrets[secret])
    }
    
    @Test("Base64 without padding means the same")
    func missingPadding() throws {
        let key = try VaultKey(recoveryKey: VaultFixture.recoveryKey)
        let unpadded = VaultFixture.sealed[.masterKey]?.mapValues { $0.replacing("=", with: "") }
        
        #expect(try key.open(#require(SealedSecret(unpadded)), as: .masterKey) == VaultFixture.secrets[.masterKey])
    }
    
    @Test("A secret from another place in the vault doesn't open")
    func swappedSecrets() throws {
        let key = try VaultKey(recoveryKey: VaultFixture.recoveryKey)
        let sealed = try #require(SealedSecret(VaultFixture.sealed[.masterKey]))
        
        #expect(throws: VaultKey.Failure.self) { try key.open(sealed, as: .selfSigningKey) }
    }
    
    @Test("Anything that isn't a recovery key is refused", arguments: [
        "",
        "EsT6 pH3V 8ETE vZRR m5se ud18 jUMM YFe1 a2tU mKNH 26cP divc", // One wrong character.
        "EsT6 pH3V 8ETE vZRR m5se ud18 jUMM YFe1 a2tU mKNH 26cP", // Cut off.
        "EsT6 pH3V 8ETE vZRR m5se ud18 jUMM YFe1 a2tU mKNH 26cP divb divb divb", // Too long.
        "O0Il" // Characters that recovery keys leave out.
    ])
    func refusesOtherText(text: String) {
        #expect(throws: VaultKey.Failure.self) { try VaultKey(recoveryKey: text) }
    }
}
