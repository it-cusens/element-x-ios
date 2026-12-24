//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// The bell in the bar of a thread: shows whether new replies notify the member, and switches that off and on.
struct ThreadNotificationsButton: View {
    let isOn: Bool
    let isBusy: Bool
    let action: () async -> Void
    
    var body: some View {
        Button {
            Task { await action() }
        } label: {
            CompoundIcon(isOn ? \.notifications : \.notificationsOff)
        }
        .accessibilityLabel(ThreadNotificationsTexts[isOn ? "thread_notifications_turn_off" : "thread_notifications_turn_on"])
        .disabled(isBusy)
    }
}

/// Our own texts, from `ThreadNotifications.xcstrings`.
enum ThreadNotificationsTexts {
    static subscript(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: nil, table: "ThreadNotifications")
    }
}

// MARK: - Previews

struct ThreadNotificationsButton_Previews: PreviewProvider {
    static var previews: some View {
        HStack(spacing: 24) {
            ThreadNotificationsButton(isOn: true, isBusy: false) { }
            ThreadNotificationsButton(isOn: false, isBusy: false) { }
            ThreadNotificationsButton(isOn: true, isBusy: true) { }
        }
    }
}
