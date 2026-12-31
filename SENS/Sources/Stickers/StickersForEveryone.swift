//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import MatrixRustSDK

// The stickers that every member can send are kept in the space SENS General, and the library finds them in the rooms below it.
// Private chats are in no space, so ``ImagePackProvider`` looks there as well.

nonisolated extension ClientProtocol {
    /// The space SENS General, if the member is in it.
    var stickerSpace: Room? {
        rooms().first { $0.canonicalAlias() == SENSConfiguration.generalSpace && $0.isSpace() && $0.membership() == .joined }
    }
}

extension [ImagePack] {
    /// These packs, then the ones of `space` that aren't among them yet and aren't empty.
    func addingPacks(of space: Room?) async -> [ImagePack] {
        guard let space else { return self }
        do {
            return try await self + space.roomImagePacks().map(ImagePack.init).filter { !$0.images.isEmpty && !map(\.id).contains($0.id) }
        } catch {
            MXLog.error("Failed loading the stickers for everyone: \(error)")
            return self
        }
    }
}
