//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import CommonCrypto
import CryptoKit
import Foundation

/// The secrets a member's vault holds, by their account data type.
nonisolated enum VaultSecret: String, CaseIterable {
    case masterKey = "m.cross_signing.master"
    case selfSigningKey = "m.cross_signing.self_signing"
    case userSigningKey = "m.cross_signing.user_signing"
    case backupKey = "m.megolm_backup.v1"
    
    static let crossSigning: [VaultSecret] = [.masterKey, .selfSigningKey, .userSigningKey]
}

/// A secret as it is kept in the vault, encrypted with a recovery key.
struct SealedSecret: Equatable {
    let iv: String
    let ciphertext: String
    let mac: String
    
    init(iv: String, ciphertext: String, mac: String) {
        self.iv = iv
        self.ciphertext = ciphertext
        self.mac = mac
    }
    
    init?(_ json: Any?) {
        guard let json = json as? [String: Any],
              let iv = json["iv"] as? String,
              let ciphertext = json["ciphertext"] as? String,
              let mac = json["mac"] as? String else { return nil }
        self.init(iv: iv, ciphertext: ciphertext, mac: mac)
    }
}

/// A recovery key that opens secrets the way the Matrix specification describes (`m.secret_storage.v1.aes-hmac-sha2`).
///
/// The SDK only opens the vault with the member's main key. The one SENS keeps can be a second key.
struct VaultKey {
    enum Failure: Error { case notARecoveryKey, wrongKey(VaultSecret), damagedSecret(VaultSecret) }
    
    private static let alphabet = Array("123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz")
    private static let prefix: [UInt8] = [0x8B, 0x01]
    
    private let key: SymmetricKey
    
    init(recoveryKey: String) throws(Failure) {
        // Two bytes of prefix, the key itself and a byte that makes all of them add up to zero.
        var bytes = [UInt8](repeating: 0, count: 35)
        for character in recoveryKey where !character.isWhitespace {
            guard var carry = Self.alphabet.firstIndex(of: character) else { throw .notARecoveryKey }
            for index in bytes.indices.reversed() {
                carry += Int(bytes[index]) * 58
                bytes[index] = UInt8(carry & 0xFF)
                carry >>= 8
            }
            guard carry == 0 else { throw .notARecoveryKey }
        }
        guard Array(bytes.prefix(2)) == Self.prefix, bytes.reduce(0, ^) == 0 else { throw .notARecoveryKey }
        key = SymmetricKey(data: bytes[2..<34])
    }
    
    func open(_ sealed: SealedSecret, as secret: VaultSecret) throws(Failure) -> String {
        guard let iv = Data(unpaddedBase64: sealed.iv), iv.count == kCCBlockSizeAES128,
              let ciphertext = Data(unpaddedBase64: sealed.ciphertext),
              let mac = Data(unpaddedBase64: sealed.mac) else { throw .damagedSecret(secret) }
        
        let keys = HKDF<SHA256>.deriveKey(inputKeyMaterial: key,
                                          salt: Data(count: 32),
                                          info: Data(secret.rawValue.utf8),
                                          outputByteCount: 64).withUnsafeBytes { Data($0) }
        guard HMAC<SHA256>.isValidAuthenticationCode(mac, authenticating: ciphertext, using: SymmetricKey(data: keys.suffix(32))) else {
            throw .wrongKey(secret)
        }
        guard let plaintext = decrypt(ciphertext, key: keys.prefix(32), iv: iv),
              let text = String(data: plaintext, encoding: .utf8) else { throw .damagedSecret(secret) }
        return text
    }
    
    /// AES-256 in counter mode, which CryptoKit doesn't have.
    private func decrypt(_ ciphertext: Data, key: Data, iv: Data) -> Data? {
        var cryptor: CCCryptorRef?
        defer { CCCryptorRelease(cryptor) }
        
        let created = key.withUnsafeBytes { key in
            iv.withUnsafeBytes { iv in
                CCCryptorCreateWithMode(CCOperation(kCCDecrypt), CCMode(kCCModeCTR), CCAlgorithm(kCCAlgorithmAES), CCPadding(ccNoPadding),
                                        iv.baseAddress, key.baseAddress, key.count, nil, 0, 0, CCModeOptions(kCCModeOptionCTR_BE), &cryptor)
            }
        }
        guard created == kCCSuccess else { return nil }
        
        var plaintext = Data(count: ciphertext.count)
        var written = 0
        let updated = plaintext.withUnsafeMutableBytes { plaintext in
            ciphertext.withUnsafeBytes { ciphertext in
                CCCryptorUpdate(cryptor, ciphertext.baseAddress, ciphertext.count, plaintext.baseAddress, plaintext.count, &written)
            }
        }
        return updated == kCCSuccess && written == ciphertext.count ? plaintext : nil
    }
}

private extension Data {
    /// Matrix leaves out the padding at the end of base64, some clients write it.
    init?(unpaddedBase64 text: String) {
        let bare = text.trimmingCharacters(in: CharacterSet(charactersIn: "="))
        self.init(base64Encoded: bare.padding(toLength: (bare.count + 3) / 4 * 4, withPad: "=", startingAt: 0))
    }
}
