//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

extension View {
    /// Puts the buttons of the start screen on a sheet in front of the landscape that members know from SENS Participă.
    @ViewBuilder
    func onStartSheet(_ isShown: Bool) -> some View {
        if isShown {
            padding(.top, 24)
                .background { StartSheet() }
        } else {
            self
        }
    }
    
    /// Keeps the logo in the sky, above the landscape's hills.
    func aboveStartLandscape() -> some View {
        modifier(AboveLandscapeModifier())
    }
}

private struct AboveLandscapeModifier: ViewModifier {
    /// Under the logo. On a small phone it's what the screen has left.
    private let skyHeight: CGFloat = 283
    /// Empty space at the top of the logo's picture. On a small phone the logo moves up by as much, away from the cloud and the birds.
    private let emptyEdge: CGFloat = 20
    
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    
    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(maxHeight: emptyEdge)
            content
                .padding(.top, -emptyEdge)
            Color.clear
                .frame(maxHeight: dynamicTypeSize.isAccessibilitySize ? 0 : skyHeight)
                .layoutPriority(1) // The space above the logo only gets the rest.
        }
        .layoutPriority(1) // The space around it only gets the rest.
    }
}

private struct StartSheet: View {
    private let cornerRadius: CGFloat = 32
    
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    
    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: cornerRadius, topTrailingRadius: cornerRadius)
            .fill(.compound.bgCanvasDefault)
            .padding(.bottom, -1000) // To the end of the screen. On an iPad, the buttons are further up.
            .padding(.horizontal, verticalSizeClass == .compact ? -100 : 0) // On a phone on its side, beside the camera too.
            .background(alignment: .top) {
                // A phone on its side only has room for the buttons, and very large text needs all of the screen.
                if verticalSizeClass == .regular, !dynamicTypeSize.isAccessibilitySize {
                    landscape
                }
            }
    }
    
    /// Lower on a small phone, so that the logo has the sky for itself.
    private func landscapeHeight(onScreenOf height: CGFloat) -> CGFloat {
        min(350, height * 0.46)
    }
    
    /// Ends behind the sheet's round corners, a little below the feet of the people in it.
    private var landscape: some View {
        Image("start-landscape")
            .resizable()
            .scaledToFill()
            .containerRelativeFrame(.vertical, alignment: .bottom) { height, _ in landscapeHeight(onScreenOf: height) }
            .frame(maxWidth: .infinity)
            .visualEffect { [cornerRadius] content, geometry in
                content.offset(y: cornerRadius - geometry.size.height) // An alignment guide would be ignored here.
            }
            .accessibilityHidden(true)
    }
}
