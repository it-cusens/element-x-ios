//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// The top of the confirm screen. Says why SENS's key didn't confirm the phone, so that the member knows what to do.
struct ConfirmScreenHeader: View {
    let storedKey: StoredKeyCheck?
    /// Whether the member can confirm the phone another way, `nil` until that's known.
    let hasOptions: Bool?
    let learnMoreURL: URL
    
    var body: some View {
        switch (hasOptions, storedKey?.reason) {
        case (.some(false), _):
            confirmHeader(message: L10n.screenEncryptionResetNoOptionsSubtitle)
        case (_, .unreachable):
            TitleAndIcon(title: String(localized: "key_unreachable_title", table: "Help"),
                         subtitle: String(localized: "key_unreachable_message", table: "Help"),
                         icon: \.keyOffSolid,
                         iconStyle: .defaultSolid,
                         button: .init(title: storedKey?.isTryingAgain == true ? L10n.commonLoading : String(localized: "try_again", table: "SENS")) {
                             Task { await storedKey?.tryAgain() }
                         })
        case (.some(true), .noWorkingKey):
            confirmHeader(message: String(localized: "no_working_key_message", table: "Help"))
        default:
            confirmHeader(message: L10n.screenIdentityConfirmationSubtitle)
        }
    }
    
    private func confirmHeader(message: String) -> some View {
        TitleAndIcon(title: L10n.screenIdentityConfirmationTitle,
                     subtitle: message,
                     icon: \.lockSolid,
                     iconStyle: .defaultSolid,
                     button: .init(title: L10n.actionLearnMore) {
                         UIApplication.shared.open(learnMoreURL)
                     })
    }
}

// MARK: - Previews

struct ConfirmScreenHeader_Previews: PreviewProvider {
    static var previews: some View {
        header(reason: .unreachable, hasOptions: true)
            .previewDisplayName("Key unreachable")
        header(reason: .noWorkingKey, hasOptions: true)
            .previewDisplayName("No working key")
        header(reason: .noWorkingKey, hasOptions: false)
            .previewDisplayName("Only the reset is left")
    }
    
    private static func header(reason: StoredKeyCheck.Reason, hasOptions: Bool) -> some View {
        ConfirmScreenHeader(storedKey: .init(reason: reason), hasOptions: hasOptions, learnMoreURL: "https://example.com")
            .padding()
    }
}
