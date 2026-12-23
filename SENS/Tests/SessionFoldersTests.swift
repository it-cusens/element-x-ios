//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import MatrixRustSDK
import Testing

struct SessionFoldersTests {
    @Test
    func staysSignedInWhenTheAppFolderMoves() throws {
        let current = SessionDirectories()
        try FileManager.default.createDirectory(at: current.dataDirectory, withIntermediateDirectories: true)
        defer { try? current.delete() }
        
        #expect(try restored(savedAt("/old", name: current.dataDirectory.lastPathComponent)) == current)
    }
    
    @Test
    func keepsThePathWhenNothingIsFound() throws {
        let saved = savedAt("/old", name: UUID().uuidString)
        
        #expect(try restored(saved) == saved)
    }
    
    private func savedAt(_ path: String, name: String) -> SessionDirectories {
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        return SessionDirectories(dataDirectory: folder.appending(components: "Sessions", name),
                                  cacheDirectory: folder.appending(components: "Caches", name))
    }
    
    /// The folders after the token was saved in the keychain and read again.
    private func restored(_ directories: SessionDirectories) throws -> SessionDirectories {
        let token = RestorationToken(session: Session(accessToken: "1234",
                                                      refreshToken: nil,
                                                      userId: "@user:example.com",
                                                      deviceId: "D3V1C3",
                                                      homeserverUrl: "https://matrix.example.com",
                                                      oauthData: nil,
                                                      slidingSyncVersion: .unstable),
                                     sessionDirectories: directories,
                                     passphrase: Data("passphrase".utf8),
                                     pusherNotificationClientIdentifier: nil)
        return try JSONDecoder().decode(RestorationToken.self, from: JSONEncoder().encode(token)).sessionDirectories
    }
}
