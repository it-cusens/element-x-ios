//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// The lime dot for something new that has no number: an invitation, replies in a thread, or a conversation marked as unread.
///
/// The ring keeps it visible on the light screen.
struct UnreadDot: View {
    var size: CGFloat = 12
    
    var body: some View {
        Circle()
            .fill(Shade.lime.color)
            .strokeBorder(.compound.iconAccentPrimary, lineWidth: 2)
            .scaledFrame(size: size)
    }
}
