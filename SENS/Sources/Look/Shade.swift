//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import SwiftUI

/// A colour of SENS's look for the light and the dark screen, and stronger ones for people who switched on "Increase Contrast".
///
/// `ShadeTests` checks that every text can be read on what lies under it.
nonisolated struct Shade { // The system also asks for the colour of a text away from the main thread.
    let color: Color
    let uiColor: UIColor
    
    init(_ light: UInt32, dark: UInt32, strong: (light: UInt32, dark: UInt32)? = nil) {
        let normal = (light: light, dark: dark)
        let uiColor = UIColor { traits in
            let pair = traits.accessibilityContrast == .high ? strong ?? normal : normal
            return UIColor(rgb: traits.userInterfaceStyle == .dark ? pair.dark : pair.light)
        }
        self.uiColor = uiColor
        color = Color(uiColor: uiColor)
    }
    
    // MARK: - Surfaces
    
    // In the dark, surfaces and texts have Element's own greys. With a green tint, they were too much beside the green header.
    
    static let paper = Shade(0xFBFBF7, dark: 0x101317)
    static let raised = Shade(0xFFFFFF, dark: 0x1D1F24)
    /// Behind the groups of a form or a settings page.
    static let form = Shade(0xF0F2EA, dark: 0x101317, strong: (0xE4E9DB, 0x101317))
    static let mist = Shade(0xF0F2EA, dark: 0x1D1F24, strong: (0xE4E9DB, 0x26282D))
    static let stone = Shade(0xE4E9DB, dark: 0x26282D, strong: (0xD8DECE, 0x2B2E33))
    /// Messages of others.
    static let received = Shade(0xEFF1E8, dark: 0x212B22, strong: (0xE4E9DB, 0x2F3B31))
    /// One's own messages.
    static let leaf = Shade(0xD5E8CE, dark: 0x22432A, strong: (0xC3DDBA, 0x2A5535))
    static let paleLeaf = Shade(0xE4EFDF, dark: 0x1F3A24)
    /// Behind the name in a message that mentions the member, also in their own messages.
    static let mention = Shade(0xB9D9B0, dark: 0x2F5A39, strong: (0xA9CF9E, 0x38693F))
    /// Behind a message that was just looked up, in steps that end in the colour of the screen.
    static let lookedUp = [Shade(0xCAE2C0, dark: 0x24392A), Shade(0xDFEDD8, dark: 0x1B2822), Shade(0xEDF4E7, dark: 0x161E1D), Shade(0xF4F7EF, dark: 0x13181A)]
    /// The top of the screen. Everything on it has the dark screen's colours.
    static let header = Shade(0x0C5118, dark: 0x0A3D13)
    /// How much white lies over the header behind its buttons and the name of a room.
    static let whiteOnHeader = 0.14
    
    // MARK: - Texts and icons
    
    static let ink = Shade(0x1B2820, dark: 0xEBEEF2, strong: (0x111A14, 0xF2F5F7))
    static let quietInk = Shade(0x56635A, dark: 0xA3AAB4, strong: (0x3C473F, 0xC8CED5))
    /// Texts about what isn't possible, such as writing in a room.
    static let disabledInk = Shade(0x68756C, dark: 0x808994, strong: (0x56635A, 0x9199A4))
    static let faded = Shade(0x7A877D, dark: 0x808994, strong: (0x5F6B62, 0x9199A4))
    static let pale = Shade(0x9AA69D, dark: 0x656C76, strong: (0x7F8C83, 0x808994))
    static let green = Shade(0x0C5118, dark: 0x93D184, strong: (0x083A11, 0xB4E2A8))
    static let greenOnLeaf = Shade(0x0A4214, dark: 0xA9D9A0, strong: (0x07300F, 0xC6E9BF))
    /// Switches, cursors and the like.
    static let fern = Shade(0x2F7A3D, dark: 0x4F9F5C, strong: (0x1E6B2C, 0x6FB87A))
    /// Warnings, and what deletes something.
    static let red = Shade(0xBD1422, dark: 0xFF8A82, strong: (0x99001A, 0xFFB0A9))
    /// The same red would be too weak in the header.
    static let redInHeader = Shade(0xFFB0A9, dark: 0xFFB0A9)
    /// SENS's lime is so bright that it's only for small things that should be found at a glance.
    static let lime = Shade(0x91FF00, dark: 0x91FF00)
    /// The number on a tab, which the system writes in white.
    static let tabNumber = Shade(0x0C5118, dark: 0x2F7A3D)
    
    // MARK: - Lines
    
    static let line = Shade(0xB4C1B0, dark: 0x46544A, strong: (0x7F8C83, 0x7F8E81))
    static let quietLine = Shade(0xD3DACB, dark: 0x354037, strong: (0xB4C1B0, 0x46544A))
    static let separator = Shade(0xE2E5DA, dark: 0x28332A, strong: (0xC9CFBF, 0x3A473D))
    static let greenLine = Shade(0x8DBE82, dark: 0x2F5236, strong: (0x5E9A56, 0x4F8659))
    
    // MARK: - Buttons
    
    static let button = Shade(0x0C5118, dark: 0xDCEFD5, strong: (0x083A11, 0xE9F6E4))
    static let pressedButton = Shade(0x2C6B37, dark: 0xA9C9A1)
    static let disabledButton = Shade(0xA9B5AA, dark: 0x4A4F55, strong: (0x7F8C83, 0x656C76))
    /// Texts and icons on the buttons.
    static let onGreen = Shade(0xFFFFFF, dark: 0x101317)
    static let send = Shade(0x0C5118, dark: 0x3F924E, strong: (0x083A11, 0x3F924E))
    static let pressedSend = Shade(0x2C6B37, dark: 0x5BAE68)
    
    // MARK: - People and rooms
    
    static let sky = Shade(0xDCEBEE, dark: 0x1C3840)
    static let onSky = Shade(0x1F4D59, dark: 0x9CCEDB)
    static let sun = Shade(0xFAEEC4, dark: 0x3B3212)
    static let onSun = Shade(0x5F4A0A, dark: 0xE5CC7A)
    static let lilac = Shade(0xECE5F3, dark: 0x33284A)
    static let onLilac = Shade(0x4E3569, dark: 0xC9B4E6)
    static let rose = Shade(0xF8DFDC, dark: 0x462423)
    static let onRose = Shade(0x7A2B2B, dark: 0xF0B0A9)
    static let peach = Shade(0xFBE6DA, dark: 0x442B1B)
    static let onPeach = Shade(0x7A3F1F, dark: 0xEFB891)
    
    // MARK: - Spaces
    
    // One colour for each `SpaceGroup`. SENS General has `green`, so none of these is a green.
    
    static let branch = Shade(0x255C99, dark: 0x93BEEE, strong: (0x17406E, 0xBBD7F6))
    static let behindBranch = Shade(0xDCE8F5, dark: 0x1B3350)
    static let commission = Shade(0x6B5208, dark: 0xE5CC7A, strong: (0x4A3805, 0xF2E0A6))
    static let behindCommission = sun
    static let department = Shade(0x6A4397, dark: 0xC9B4E6, strong: (0x4B2D70, 0xDFD0F3))
    static let behindDepartment = lilac
    static let otherSpace = Shade(0x8A2F3A, dark: 0xF0B0A9, strong: (0x651F29, 0xF8CFCA))
    static let behindOtherSpace = rose
}

private nonisolated extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat(rgb >> 16 & 0xFF) / 255,
                  green: CGFloat(rgb >> 8 & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255,
                  alpha: 1)
    }
}
