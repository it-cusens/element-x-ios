//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import SwiftUI

extension View {
    /// Offers help before the identity reset. Members lost their old messages with it, often without knowing what it does.
    func offersHelpBeforeReset(isPresented: Binding<Bool>, isKeyUnreachable: Bool, onReset: @escaping () -> Void) -> some View {
        alert(Text("cannot_confirm_title", tableName: "SENS"), isPresented: isPresented) {
            Button(String(localized: "ask_for_help", table: "SENS")) { HelpMail.open(about: .confirming(.unverified)) }
            Button(String(localized: "start_over", table: "SENS"), role: .destructive, action: onReset)
            Button(L10n.actionCancel, role: .cancel) { }
        } message: {
            if isKeyUnreachable {
                Text("cannot_confirm_yet_message", tableName: "Help")
            } else {
                Text("cannot_confirm_message", tableName: "SENS")
            }
        }
    }
}

/// What a member without access to the chat needs help with.
enum HelpTopic {
    case signingIn
    case confirming(SessionVerificationState)
}

/// An e-mail to our IT team. It carries the app's version, whether the phone is confirmed, and nothing else about the member.
enum HelpMail {
    static func url(about topic: HelpTopic, appVersion: String) -> URL? {
        let (subject, status): (String.LocalizationValue, String.LocalizationValue) = switch topic {
        case .signingIn: ("mail_subject_signing_in", "mail_signed_out")
        case .confirming(.verified): ("mail_subject_confirming", "mail_confirmed")
        case .confirming(.unverified): ("mail_subject_confirming", "mail_not_confirmed")
        case .confirming(.unknown): ("mail_subject_confirming", "mail_not_known")
        }
        
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = SENSConfiguration.helpAddress
        components.queryItems = [
            .init(name: "subject", value: String(localized: subject, table: "Help")),
            .init(name: "body", value: String(format: String(localized: "mail_body", table: "Help"), appVersion, String(localized: status, table: "Help")))
        ]
        return components.url
    }
    
    /// Opens the guide where no mail app is set up.
    static func open(about topic: HelpTopic) {
        guard let mail = url(about: topic, appVersion: InfoPlistReader.main.bundleShortVersionString) else { return }
        UIApplication.shared.open(mail) { opened in
            if !opened {
                UIApplication.shared.open(SENSConfiguration.lockedOutGuideURL)
            }
        }
    }
}
