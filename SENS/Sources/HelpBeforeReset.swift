//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import SwiftUI

extension View {
    /// Offers help before the identity reset. Members lost their old messages with it, often without knowing what it does.
    func offersHelpBeforeReset(isPresented: Binding<Bool>, onReset: @escaping () -> Void) -> some View {
        alert(Text("cannot_confirm_title", tableName: "SENS"), isPresented: isPresented) {
            Button(String(localized: "ask_for_help", table: "SENS")) { HelpMail.open() }
            Button(String(localized: "start_over", table: "SENS"), role: .destructive, action: onReset)
            Button(L10n.actionCancel, role: .cancel) { }
        } message: {
            Text("cannot_confirm_message", tableName: "SENS")
        }
    }
}

/// An e-mail to our IT team. It carries the app's version and nothing about the member.
enum HelpMail {
    static func url(appVersion: String) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = SENSConfiguration.helpAddress
        components.queryItems = [
            .init(name: "subject", value: String(localized: "help_mail_subject", table: "SENS")),
            .init(name: "body", value: String(format: String(localized: "help_mail_body", table: "SENS"), appVersion))
        ]
        return components.url
    }
    
    /// Opens the guide where no mail app is set up.
    static func open() {
        guard let mail = url(appVersion: InfoPlistReader.main.bundleShortVersionString) else { return }
        UIApplication.shared.open(mail) { opened in
            if !opened {
                UIApplication.shared.open(SENSConfiguration.lockedOutGuideURL)
            }
        }
    }
}
