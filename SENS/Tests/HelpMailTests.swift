//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct HelpMailTests {
    @Test("The e-mail says which version it is and whether the phone is confirmed",
          arguments: [(HelpTopic.signingIn, "mail_signed_out"),
                      (.confirming(.unverified), "mail_not_confirmed"),
                      (.confirming(.verified), "mail_confirmed"),
                      (.confirming(.unknown), "mail_not_known")])
    func carriesVersionAndStatus(topic: HelpTopic, status: String) throws {
        let url = try #require(HelpMail.url(about: topic, appVersion: "26.12.3"))
        let mail = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let body = try #require(mail.queryItems?.first { $0.name == "body" }?.value)
        
        #expect(mail.scheme == "mailto")
        #expect(mail.path == SENSConfiguration.helpAddress)
        #expect(mail.queryItems?.map(\.name) == ["subject", "body"])
        // The whole text, so that nothing private gets into it unnoticed.
        #expect(body == String(format: text("mail_body"), "26.12.3", text(status)))
    }
    
    @Test("Element's screen inside still starts and stops")
    func forwardsToElementsScreen() {
        let screen = ScreenStandIn()
        let screenWithHelp = screen.withHelp { .signingIn }
        
        screenWithHelp.start()
        #expect(screen.calls == ["start"])
        
        screenWithHelp.stop()
        #expect(screen.calls == ["start", "stop"])
        #expect("\(screenWithHelp)" == "\(screen)")
    }
    
    @Test("The button is there until the phone is confirmed", arguments: [SessionVerificationState.unknown, .unverified, .verified])
    func leavesConfirmedPhoneAlone(state: SessionVerificationState) {
        let userSession = UserSessionMock(.init())
        userSession.sessionSecurityStatePublisher = .init(.init(verificationState: state, recoveryState: .unknown))
        let screen = ScreenStandIn()
        
        #expect((screen.withHelp(for: userSession) === screen) == (state == .verified))
    }
    
    @Test(arguments: ["en", "ro"])
    func isTranslated(language: String) throws {
        let folder = try #require(Bundle.app.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: folder))
        
        for key in ["ask_for_help", "cannot_confirm_message", "cannot_confirm_title", "server_unreachable_message", "server_unreachable_title",
                    "start_over", "try_again"] {
            #expect(bundle.localizedString(forKey: key, value: nil, table: "SENS") != key)
        }
        for key in ["cannot_confirm_yet_message", "help", "help_message", "key_unreachable_message", "key_unreachable_title", "mail_body", "mail_confirmed",
                    "mail_not_confirmed", "mail_not_known", "mail_signed_out", "mail_subject_confirming", "mail_subject_signing_in", "need_help",
                    "no_working_key_message", "open_guide", "write_mail"] {
            #expect(bundle.localizedString(forKey: key, value: nil, table: "Help") != key)
        }
    }
    
    private func text(_ key: String) -> String {
        Bundle.app.localizedString(forKey: key, value: nil, table: "Help")
    }
}

private final class ScreenStandIn: CoordinatorProtocol {
    private(set) var calls: [String] = []
    
    func start() {
        calls.append("start")
    }
    
    func stop() {
        calls.append("stop")
    }
}
