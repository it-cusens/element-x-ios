//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

extension AlertInfo where T == AuthenticationStartScreenAlertType {
    /// Our app only knows one server, so a server it can't use is a connection problem or our own maintenance.
    static func serverUnreachable(onTryAgain: @escaping () -> Void) -> Self {
        .init(id: .serverUnreachable,
              title: String(localized: "server_unreachable_title", table: "SENS"),
              message: String(localized: "server_unreachable_message", table: "SENS"),
              primaryButton: .init(title: String(localized: "try_again", table: "SENS"), action: onTryAgain),
              secondaryButton: .init(title: L10n.actionCancel, role: .cancel, action: nil))
    }
}
