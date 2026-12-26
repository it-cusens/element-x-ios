//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import SwiftUI

/// The slanted frame of SENS's logo, around the pictures of rooms. People's pictures are round.
nonisolated struct SlantedShape: Shape {
    func path(in rect: CGRect) -> Path {
        let corners = [(x: 0.03, y: 0.14), (x: 1, y: 0), (x: 0.95, y: 0.86), (x: 0, y: 1)]
        return Path { path in
            path.addLines(corners.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) })
            path.closeSubpath()
        }
    }
}
