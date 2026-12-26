//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// SENS's colours in place of Element's: warm paper, leaf green for one's own messages, and dark green for buttons.
///
/// Links and information stay blue and warnings red, because people know them that way from everywhere else.
enum SENSLook {
    /// Replaces the colours. It has to happen before the first screen is made.
    static func apply() {
        for token in tokens {
            Color.compound.override(token.color, with: token.shade.color)
            UIColor.compound.override(token.uiColor, with: token.uiShade.uiColor)
        }
        Color.compound._bgBubbleIncoming = Shade.received.color
        Color.compound._bgBubbleOutgoing = Shade.leaf.color
        Color.compound.decorativeColors = people.map { .init(background: $0.background.color, text: $0.text.color) }
    }
    
    /// One of Element's colours, once for SwiftUI and once for UIKit, and ours in its place.
    struct Token {
        let color: KeyPath<CompoundColorTokens, Color>
        let uiColor: KeyPath<CompoundUIColorTokens, UIColor> & Sendable
        let shade: Shade
        let uiShade: Shade
        
        init(_ color: KeyPath<CompoundColorTokens, Color>, _ uiColor: KeyPath<CompoundUIColorTokens, UIColor> & Sendable, _ shade: Shade, inUIKit uiShade: Shade? = nil) {
            self.color = color
            self.uiColor = uiColor
            self.shade = shade
            self.uiShade = uiShade ?? shade
        }
    }
    
    static let tokens = [surfaces, texts, icons, lines, actions, badges, gradients].flatMap { $0 }
    
    private static let surfaces: [Token] = [
        .init(\.bgCanvasDefault, \.bgCanvasDefault, .paper),
        .init(\.bgCanvasDefaultLevel1, \.bgCanvasDefaultLevel1, .raised),
        .init(\.bgSubtlePrimary, \.bgSubtlePrimary, .stone),
        .init(\.bgSubtleSecondary, \.bgSubtleSecondary, .mist),
        .init(\.bgSubtleSecondaryLevel0, \.bgSubtleSecondaryLevel0, .form)
    ]
    
    private static let texts: [Token] = [
        .init(\.textPrimary, \.textPrimary, .ink),
        .init(\.textSecondary, \.textSecondary, .quietInk),
        .init(\.textDisabled, \.textDisabled, .disabledInk),
        .init(\.textActionPrimary, \.textActionPrimary, .green),
        .init(\.textActionAccent, \.textActionAccent, .green),
        .init(\.textSuccessPrimary, \.textSuccessPrimary, .green),
        .init(\.textCriticalPrimary, \.textCriticalPrimary, .red),
        .init(\.textOnSolidPrimary, \.textOnSolidPrimary, .onGreen)
    ]
    
    private static let icons: [Token] = [
        .init(\.iconPrimary, \.iconPrimary, .ink),
        .init(\.iconSecondary, \.iconSecondary, .quietInk),
        .init(\.iconTertiary, \.iconTertiary, .faded),
        .init(\.iconQuaternary, \.iconQuaternary, .pale),
        .init(\.iconDisabled, \.iconDisabled, .pale),
        .init(\.iconAccentPrimary, \.iconAccentPrimary, .green, inUIKit: .tabNumber), // UIKit only draws the number on a tab with it.
        .init(\.iconAccentTertiary, \.iconAccentTertiary, .fern),
        .init(\.iconSuccessPrimary, \.iconSuccessPrimary, .green),
        .init(\.iconCriticalPrimary, \.iconCriticalPrimary, .red),
        .init(\.iconOnSolidPrimary, \.iconOnSolidPrimary, .onGreen)
    ]
    
    private static let lines: [Token] = [
        .init(\.borderInteractivePrimary, \.borderInteractivePrimary, .faded),
        .init(\.borderInteractiveSecondary, \.borderInteractiveSecondary, .line),
        .init(\.borderDisabled, \.borderDisabled, .quietLine),
        .init(\.separatorPrimary, \.separatorPrimary, .separator),
        .init(\.borderAccentPrimary, \.borderAccentPrimary, .green),
        .init(\.borderAccentSubtle, \.borderAccentSubtle, .greenLine),
        .init(\.borderSuccessSubtle, \.borderSuccessSubtle, .greenLine)
    ]
    
    private static let actions: [Token] = [
        .init(\.bgActionPrimaryRest, \.bgActionPrimaryRest, .button),
        .init(\.bgActionPrimaryPressed, \.bgActionPrimaryPressed, .pressedButton),
        .init(\.bgActionPrimaryDisabled, \.bgActionPrimaryDisabled, .disabledButton),
        .init(\.bgAccentRest, \.bgAccentRest, .send),
        .init(\.bgAccentPressed, \.bgAccentPressed, .pressedSend),
        .init(\.bgAccentSelected, \.bgAccentSelected, .paleLeaf)
    ]
    
    private static let badges: [Token] = [
        .init(\.bgBadgePrimary, \.bgBadgePrimary, .ink),
        .init(\.bgBadgeDefault, \.bgBadgeDefault, .paper),
        .init(\.bgBadgeAccent, \.bgBadgeAccent, .mention),
        .init(\.textBadgeAccent, \.textBadgeAccent, .greenOnLeaf),
        .init(\.bgSuccessSubtle, \.bgSuccessSubtle, .paleLeaf)
    ]
    
    private static let gradients: [Token] = [
        .init(\.gradientSubtleStop1, \.gradientSubtleStop1, .lookedUp[0]),
        .init(\.gradientSubtleStop2, \.gradientSubtleStop2, .lookedUp[1]),
        .init(\.gradientSubtleStop3, \.gradientSubtleStop3, .lookedUp[2]),
        .init(\.gradientSubtleStop4, \.gradientSubtleStop4, .lookedUp[3]),
        .init(\.gradientSubtleStop5, \.gradientSubtleStop5, .paper),
        .init(\.gradientSubtleStop6, \.gradientSubtleStop6, .paper),
        .init(\.gradientActionStop1, \.gradientActionStop1, .greenLine),
        .init(\.gradientActionStop2, \.gradientActionStop2, .fern),
        .init(\.gradientActionStop3, \.gradientActionStop3, .send),
        .init(\.gradientActionStop4, \.gradientActionStop4, .send),
        // These two end in the colour of the screen.
        .init(\.gradientInfoStop2, \.gradientInfoStop2, .paper),
        .init(\.gradientCriticalStop2, \.gradientCriticalStop2, .paper)
    ]
    
    /// The background of people and rooms without a picture, with its letter. A person's name over a message has the letter's colour.
    static let people: [(background: Shade, text: Shade)] = [
        (.paleLeaf, .greenOnLeaf),
        (.sky, .onSky),
        (.sun, .onSun),
        (.lilac, .onLilac),
        (.rose, .onRose),
        (.peach, .onPeach)
    ]
}
