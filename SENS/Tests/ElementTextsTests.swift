//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

final class ElementTextsTests {
    init() {
        Bundle.overrideLocalizations = ["ro"]
    }
    
    isolated deinit {
        Bundle.overrideLocalizations = nil
    }
    
    @Test("Our Romanian replaces Element's and English stays Element's")
    func textOfOurs() {
        #expect(L10n.actionLearnMore == "Află mai multe")
        #expect(L10n.a11yAddReaction("👍") == "Adaugă reacția 👍")
        
        Bundle.overrideLocalizations = ["en"]
        #expect(L10n.actionLearnMore == "Learn more")
    }
    
    @Test("A text that we didn't rewrite stays Element's")
    func textOfElement() {
        #expect(L10n.commonSendingFailed == "Nu s-a putut trimite")
    }
    
    @Test("English (US) has our English too, and Element's American spelling where we have no text")
    func americanEnglish() {
        Bundle.overrideLocalizations = ["en-US"]
        #expect(L10n.commonUnableToDecryptNoAccess == "Sent before you joined, so you can't see it")
        #expect(L10n.commonFavourite == "Favorite")
    }
    
    @Test("Texts with a number use the right Romanian form", arguments: [(1, "1 mesaj"), (3, "3 mesaje"), (20, "20 de mesaje")])
    func textWithNumber(count: Int, messages: String) {
        #expect(L10n.actionForwardMessages(count) == "Trimite mai departe \(messages)")
        
        Bundle.overrideLocalizations = ["en"]
        #expect(L10n.actionForwardMessages(count) == "Forward \(count) \(count == 1 ? "message" : "messages")")
    }
    
    @Test("The number can come before or after another part of the text", arguments: [(1, "1 persoană"), (3, "3 persoane"), (20, "20 de persoane")])
    func textWithNumberAndName(count: Int, people: String) {
        #expect(L10n.tr("Localizable", "screen_room_multiple_knock_requests_title", "Ana", count) == "Ana și încă \(people) vor să intre în cameră")
        #expect(L10n.tr("Localizable", "screen_room_timeline_reaction_including_you_a11y", count, "👍") == "Tu și încă \(people) ați reacționat cu 👍")
    }
    
    @Test("A message from before joining is explained and doesn't look like a failure",
          arguments: [("en", "Sent before you joined, so you can't see it"), ("ro", "Mesaj trimis înainte să intri tu, nu îl poți vedea")])
    func messageFromBeforeJoining(language: String, explanation: String) {
        Bundle.overrideLocalizations = [language]
        
        #expect(L10n.commonUnableToDecryptNoAccess == explanation)
        #expect(message(cause: .sentBeforeWeJoined).icon == \.history)
        
        for cause in [EncryptedRoomTimelineItem.UTDCause.verificationViolation, .insecureDevice, .historicalMessageAndBackupDisabled,
                      .historicalMessageAndDeviceIsUnverified, .witheldBySender, .withheldForUnverifiedOrInsecureDevice] {
            #expect(message(cause: cause).icon == \.block)
        }
    }
    
    @Test("Every permission that the app asks for is explained in Romanian")
    func permissions() throws {
        let romanian = try #require(Bundle.lprojBundle(for: "ro"))
        let permissions = try #require(Bundle.app.infoDictionary).keys.filter { $0.hasSuffix("UsageDescription") }
        
        #expect(!permissions.isEmpty)
        for permission in permissions {
            #expect(romanian.localizedString(forKey: permission, value: nil, table: "InfoPlist") != permission)
        }
    }
    
    @Test("The pictures compared on two devices have Romanian names")
    func comparedPictures() {
        #expect(SASL10n.localizedDescription(for: 0) == "Câine")
        #expect(SASL10n.localizedDescription(for: 63) == "Piuneză")
    }
    
    // MARK: - Helpers
    
    private func message(cause: EncryptedRoomTimelineItem.UTDCause) -> EncryptedRoomTimelineView {
        EncryptedRoomTimelineView(timelineItem: .init(id: .randomEvent,
                                                      body: "",
                                                      encryptionType: .megolmV1AesSha2(sessionID: "", cause: cause),
                                                      timestamp: .mock,
                                                      isOutgoing: false,
                                                      isEditable: false,
                                                      canBeRepliedTo: false,
                                                      sender: .init(id: "")))
    }
}
