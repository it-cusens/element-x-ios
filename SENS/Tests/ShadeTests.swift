//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import SwiftUI
import Testing

/// Checks that texts and icons can be read. The Web Content Accessibility Guidelines ask for a contrast of 4.5 for texts and 3 for icons.
struct ShadeTests {
    private let surfaces: [Shade] = [.paper, .raised, .form, .mist, .stone, .received, .leaf, .paleLeaf] + Shade.lookedUp
    
    @Test("Texts can be read on every background, also in the dark and with more contrast", arguments: Screen.allCases)
    func texts(on screen: Screen) {
        for (index, surface) in surfaces.enumerated() {
            for text in [Shade.ink, .quietInk, .green, .red] {
                #expect(screen.contrast(of: text, on: surface) >= 4.5, "Background \(index)")
            }
        }
        #expect(screen.contrast(of: .disabledInk, on: .paper) >= 4.5)
    }
    
    @Test("A mention stands out in one's own message, and can be read", arguments: Screen.allCases)
    func mentions(on screen: Screen) {
        #expect(screen.contrast(of: .greenOnLeaf, on: .mention) >= 4.5)
        #expect(screen.contrast(of: .mention, on: .leaf) >= 1.15)
    }
    
    @Test("Texts can be read on every button, also while it's pressed", arguments: Screen.allCases)
    func buttons(on screen: Screen) {
        for button in [Shade.button, .pressedButton, .send, .pressedSend, .green] {
            #expect(screen.contrast(of: .onGreen, on: button) >= 4.5)
        }
        // Element's send button has a light icon in the dark.
        #expect(screen.contrast(of: screen.isDark ? .ink : .onGreen, on: .send) >= 3)
    }
    
    @Test("The green header always has the dark screen's texts, the number on a tab is always white", arguments: Screen.allCases)
    func whiteOnGreen(on screen: Screen) {
        let header = screen.luminance(of: Shade.header.uiColor)
        #expect(Self.contrast(Screen.dark.luminance(of: Shade.ink.uiColor), header) >= 4.5)
        #expect(Self.contrast(Screen.dark.luminance(of: Shade.green.uiColor), header) >= 4.5)
        #expect(Self.contrast(screen.luminance(of: .white), screen.luminance(of: Shade.tabNumber.uiColor)) >= 4.5)
    }
    
    @Test("White texts and coloured signs can be seen on the lighter green behind the header's buttons", arguments: Screen.allCases)
    func headerButtons(on screen: Screen) {
        let button = screen.luminance(of: Shade.header.uiColor, whiteOver: Shade.whiteOnHeader)
        #expect(Self.contrast(screen.luminance(of: .white), button) >= 4.5)
        for sign in [Shade.green, .redInHeader] {
            #expect(Self.contrast(Screen.dark.luminance(of: sign.uiColor), button) >= 3)
        }
    }
    
    @Test("Icons and switches stand out from the screen", arguments: Screen.allCases)
    func icons(on screen: Screen) {
        for icon in [Shade.ink, .quietInk, .faded, .green, .fern, .red] {
            #expect(screen.contrast(of: icon, on: .paper) >= 3)
            #expect(screen.contrast(of: icon, on: .raised) >= 3)
        }
    }
    
    @Test("People's names can be read over messages, and the letters in place of their pictures", arguments: Screen.allCases)
    func people(on screen: Screen) {
        #expect(SENSLook.people.count == 6, "With another number, everyone gets another colour than in Element on the computer.")
        for (index, person) in SENSLook.people.enumerated() {
            #expect(screen.contrast(of: person.text, on: person.background) >= 4.5, "Letter \(index)")
            for surface in [Shade.paper] + Shade.lookedUp {
                #expect(screen.contrast(of: person.text, on: surface) >= 4.5, "Name \(index)")
            }
        }
    }
    
    @Test("The spaces in the room list can be read, also when a room is selected on an iPad, and the letters in place of their pictures",
          arguments: Screen.allCases)
    func spaces(on screen: Screen) {
        for space in Shade.otherSpaces + [Shade.ofSpace("Filiala Cluj"), Shade.ofSpace("SENS General")] {
            for background in [.paper, .mist, space.background] {
                #expect(screen.contrast(of: space.text, on: background) >= 4.5)
            }
        }
    }
    
    @Test("A room's picture has the slant of the logo and stays inside its square")
    func slant() {
        let square = CGRect(x: 10, y: 20, width: 100, height: 100)
        let path = SlantedShape().path(in: square)
        #expect(path.boundingRect == square)
        #expect(path.contains(CGPoint(x: square.midX, y: square.midY)))
        #expect(!path.contains(CGPoint(x: 12, y: 22)), "The upper left corner is cut off.")
    }
    
    // MARK: - Helpers
    
    /// From 1, the same colour, to 21, black on white.
    private static func contrast(_ first: Double, _ second: Double) -> Double {
        (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }
    
    enum Screen: CaseIterable {
        case light, dark, lightWithMoreContrast, darkWithMoreContrast
        
        var isDark: Bool {
            self == .dark || self == .darkWithMoreContrast
        }
        
        private var traits: UITraitCollection {
            UITraitCollection { traits in
                traits.userInterfaceStyle = isDark ? .dark : .light
                traits.accessibilityContrast = self == .light || self == .dark ? .normal : .high
            }
        }
        
        func contrast(of shade: Shade, on background: Shade) -> Double {
            ShadeTests.contrast(luminance(of: shade.uiColor), luminance(of: background.uiColor))
        }
        
        func luminance(of color: UIColor, whiteOver white: Double = 0) -> Double {
            var (red, green, blue) = (CGFloat.zero, CGFloat.zero, CGFloat.zero)
            color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: nil)
            let lighter = [red, green, blue].map { Double($0) * (1 - white) + white }
            let parts = lighter.map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        }
    }
}
