//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// The dot for something new that has no number: an invitation, replies in a thread, or a conversation marked as unread.
///
/// It's lime on the dark screen. On the light screen, lime would shine too much, so the dot is as green as the numbers.
struct UnreadDot: View {
    var size: CGFloat = 12
    
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modeWithGreenHeader) private var modeWithGreenHeader
    
    var body: some View {
        Circle()
            .fill(isScreenDark ? Shade.lime.color : .compound.iconAccentPrimary)
            .strokeBorder(.compound.iconAccentPrimary, lineWidth: 2)
            .scaledFrame(size: size)
    }
    
    /// The green header has dark colours on the light screen too.
    private var isScreenDark: Bool {
        (modeWithGreenHeader ?? colorScheme) == .dark
    }
}
