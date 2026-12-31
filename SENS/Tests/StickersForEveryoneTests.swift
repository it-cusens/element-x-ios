//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing

struct StickersForEveryoneTests {
    @Test("Everyone's stickers can be sent in a private chat, which is in no space")
    func privateChat() async throws {
        let packs = try await makeProvider(packsInRoom: [], space: makeSpace(packs: [makePack("sens")])).imagePacks().get()
        #expect(packs.map(\.id) == ["!space:example.com-sens"])
        #expect(packs.first?.isStickerPack == true)
    }
    
    @Test("In a room below the space they're listed once, after the room's own, and an empty set not at all")
    func roomBelowSpace() async throws {
        let provider = makeProvider(packsInRoom: [makePack("own", room: "!room:example.com"), makePack("sens")],
                                    space: makeSpace(packs: [makePack("sens"), makePack("new"), makePack("empty", isEmpty: true)]))
        #expect(try await provider.imagePacks().get().map(\.id) == ["!room:example.com-own", "!space:example.com-sens", "!space:example.com-new"])
    }
    
    @Test("Whoever isn't in the space, or can't load its stickers, still has the room's own")
    func noSpace() async throws {
        let own = makePack("own", room: "!room:example.com")
        #expect(try await makeProvider(packsInRoom: [own], space: nil).imagePacks().get().count == 1)
        
        let space = RoomSDKMock()
        space.roomImagePacksThrowableError = ClientError.Generic(msg: "", details: nil)
        #expect(try await makeProvider(packsInRoom: [own], space: space).imagePacks().get().count == 1)
    }
    
    @Test("Only the space SENS General counts, and only while the member is in it")
    func stickerSpace() {
        let general = makeSpace(packs: [])
        let client = ClientSDKMock()
        client.roomsReturnValue = [makeSpace(alias: "#other:cusens.eu", packs: []), makeSpace(isSpace: false, packs: []), general]
        #expect(client.stickerSpace === general)
        
        general.membershipReturnValue = .left
        #expect(client.stickerSpace == nil)
    }
    
    // MARK: - Helpers
    
    private func makeProvider(packsInRoom: [MatrixRustSDK.ImagePack], space: RoomSDKMock?) -> ImagePackProvider {
        let room = RoomSDKMock()
        room.availableImagePacksSpaceServiceReturnValue = packsInRoom
        return ImagePackProvider(room: room, spaceService: SpaceServiceSDKMock(), stickerSpace: space)
    }
    
    private func makeSpace(alias: String = "#sens-general:cusens.eu", isSpace: Bool = true, packs: [MatrixRustSDK.ImagePack]) -> RoomSDKMock {
        let space = RoomSDKMock(.init())
        space.canonicalAliasReturnValue = alias
        space.isSpaceReturnValue = isSpace
        space.roomImagePacksReturnValue = packs
        return space
    }
    
    private func makePack(_ name: String, room: String = "!space:example.com", isEmpty: Bool = false) -> MatrixRustSDK.ImagePack {
        .init(roomId: room, stateKey: name, displayName: name, avatarUrl: nil, isEmoticonPack: false, isStickerPack: true, isEnabledGlobally: false,
              attribution: nil, images: isEmpty ? [] : [.init(shortcode: "salut", url: "mxc://example.com/salut", body: "Salut", info: nil)])
    }
}
