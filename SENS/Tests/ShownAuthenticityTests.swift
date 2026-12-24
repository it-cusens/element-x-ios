//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Testing

struct ShownAuthenticityTests {
    @Test("A message opened with a key from the backup has no mark, but its menu can still explain it")
    func messageFromBackup() {
        let item = makeItem(.notGuaranteed(color: .gray))
        
        #expect(item.properties.shownAuthenticity == nil)
        #expect(!item.hasStatusIcon)
        #expect(item.properties.encryptionAuthenticity == .notGuaranteed(color: .gray))
    }
    
    @Test("Every other mark stays", arguments: [EncryptionAuthenticity.notGuaranteed(color: .red),
                                                .unknownDevice(color: .gray),
                                                .unknownDevice(color: .red),
                                                .unsignedDevice(color: .red),
                                                .unverifiedIdentity(color: .red),
                                                .verificationViolation(color: .red),
                                                .sentInClear(color: .red),
                                                .mismatchedSender(color: .red)])
    func otherMarks(authenticity: EncryptionAuthenticity) {
        let item = makeItem(authenticity)
        
        #expect(item.properties.shownAuthenticity == authenticity)
        #expect(item.hasStatusIcon)
    }
    
    @Test("A message that couldn't be sent keeps its mark")
    func failedMessage() {
        var item = makeItem(.notGuaranteed(color: .gray))
        item.properties.deliveryStatus = .sendingFailed(.unknown(reason: nil))
        
        #expect(item.hasStatusIcon)
    }
    
    private func makeItem(_ authenticity: EncryptionAuthenticity) -> TextRoomTimelineItem {
        TextRoomTimelineItem(id: .randomEvent,
                             timestamp: .mock,
                             isOutgoing: false,
                             isEditable: false,
                             canBeRepliedTo: true,
                             sender: .init(id: "@maria.pop:cusens.eu"),
                             content: .init(body: "Ne vedem joi la 18:00."),
                             properties: RoomTimelineItemProperties(encryptionAuthenticity: authenticity))
    }
}
