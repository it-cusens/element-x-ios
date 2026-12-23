//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// Copies a person's full address from their profile, which doesn't show it.
struct CopyAddressSection: View {
    let userID: String
    
    @State private var isCopied = false
    
    var body: some View {
        Section {
            ListRow(label: .default(title: title, icon: icon), kind: .button(action: copy))
        }
        .task(id: isCopied) {
            // Long enough to read, then the button can be used again.
            guard isCopied, await (try? Task.sleep(for: .seconds(3))) != nil else { return }
            isCopied = false
        }
    }
    
    private var title: String {
        String(localized: isCopied ? "address_copied" : "copy_address", table: "Names")
    }
    
    private var icon: KeyPath<CompoundIcons, Image> {
        isCopied ? \.check : \.copy
    }
    
    private func copy() {
        UIPasteboard.general.string = userID
        isCopied = true
        AccessibilityNotification.Announcement(String(localized: "address_copied", table: "Names")).post()
    }
}
