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
    @Test
    func carriesTheAppVersion() throws {
        let url = try #require(HelpMail.url(appVersion: "26.12.3"))
        let mail = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        
        #expect(mail.scheme == "mailto")
        #expect(mail.path == SENSConfiguration.helpAddress)
        #expect(mail.queryItems?.last?.value?.hasSuffix(" 26.12.3") == true)
    }
    
    @Test(arguments: ["en", "ro"])
    func isTranslated(language: String) throws {
        let folder = try #require(Bundle.app.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: folder))
        
        for key in ["ask_for_help", "cannot_confirm_message", "cannot_confirm_title", "help_mail_body", "help_mail_subject", "server_unreachable_message",
                    "server_unreachable_title", "start_over", "try_again"] {
            #expect(bundle.localizedString(forKey: key, value: nil, table: "SENS") != key)
        }
    }
}
