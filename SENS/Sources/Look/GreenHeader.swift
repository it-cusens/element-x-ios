//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

extension View {
    /// SENS's deep green at the top of the screen, with a light title and light buttons.
    ///
    /// It's for the tabs and what opens from them: conversations, threads, the list of threads and spaces. Settings, details and forms stay quiet.
    ///
    /// iOS lightens its glass as soon as a light list slides under the header, even though the header is dark.
    /// So the list ends just below it.
    ///
    /// On an iPad only the side bar has it: iOS writes the time and the date dark there, and they'd be on top of the green.
    func greenHeader() -> some View {
        modifier(GreenHeaderModifier())
    }
    
    /// For a button in the header: a circle a little lighter than the green, or a capsule if the button is wider.
    ///
    /// The system's glass would be darker than the green. Hide it with ``SwiftUI/ToolbarContent/withoutGlassInGreenHeader()``.
    /// Changes nothing where the header isn't green.
    /// - Parameter padding: Beside what's in the button. A single icon needs little, so that its circle stays round with large text.
    func greenHeaderButton(isOn: Bool = false, padding: CGFloat = 8) -> some View {
        modifier(GreenHeaderButtonModifier(isOn: isOn, padding: padding))
    }
    
    /// The same behind the name of a room, which isn't a button for SwiftUI. Elsewhere it has the system's glass.
    @available(iOS 26, *)
    func greenHeaderCapsuleOrGlass() -> some View {
        modifier(GreenHeaderCapsuleModifier())
    }
    
    /// The colour that Element gives a text or an icon, and another one in the green header, where Element's would be too weak.
    func foregroundStyle(_ color: Color, inGreenHeader headerColor: Color) -> some View {
        modifier(HeaderColorModifier(color: color, headerColor: headerColor))
    }
    
    /// For a title that's part of what's below the header, as in the search tab. The green goes on behind it.
    func titleInGreenHeader() -> some View {
        modifier(GreenTitleModifier())
    }
    
    /// Everything in the header has the dark screen's colours, but the pictures of people and rooms look as they do in the list.
    func ownModeInGreenHeader() -> some View {
        modifier(OwnModeModifier())
    }
}

extension ToolbarContent {
    func withoutGlassInGreenHeader() -> some ToolbarContent {
        WithoutGlass(item: self)
    }
}

extension EnvironmentValues {
    /// The screen's own mode if its header is green, and otherwise `nil`. In the header itself, `colorScheme` is always dark.
    @Entry var modeWithGreenHeader: ColorScheme?
}

private struct GreenHeaderModifier: ViewModifier {
    /// Between the header and the list, in the header's colour.
    private let gap: CGFloat = Compound.supportsGlass ? 1 : 0
    
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.tabViewHorizontalSizeClass) private var horizontalSizeClass
    @Environment(\.isInSidebar) private var isInSidebar
    
    private var background: UIColor {
        Shade.header.uiColor(in: colorScheme)
    }
    
    func body(content: Content) -> some View {
        if horizontalSizeClass == .regular, !isInSidebar {
            content
        } else {
            content
                .environment(\.modeWithGreenHeader, colorScheme)
                .padding(.top, gap)
                .background(alignment: .top) { Color(uiColor: background).frame(height: gap) }
                .background { if Compound.supportsGlass { BackArrow(header: background) } }
                .toolbarBackground(Color(uiColor: background), for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }
}

private struct GreenTitleModifier: ViewModifier {
    @Environment(\.modeWithGreenHeader) private var mode
    
    func body(content: Content) -> some View {
        if let mode {
            content
                .environment(\.colorScheme, .dark)
                .background(Color(uiColor: Shade.header.uiColor(in: mode)), ignoresSafeAreaEdges: .top)
        } else {
            content
        }
    }
}

private struct HeaderColorModifier: ViewModifier {
    let color: Color
    let headerColor: Color
    
    @Environment(\.modeWithGreenHeader) private var mode
    
    func body(content: Content) -> some View {
        content.foregroundStyle(mode == nil ? color : headerColor)
    }
}

private extension Shade {
    /// The header always has the dark screen's texts, so it would take the dark screen's green as well.
    func uiColor(in mode: ColorScheme) -> UIColor {
        uiColor.resolvedColor(with: .init(userInterfaceStyle: mode == .dark ? .dark : .light))
    }
}

// MARK: - Buttons

/// How much white lies over the header's green.
private enum White {
    static let button = Shade.whiteOnHeader
    static let pressed = 0.28
    static let isOn = 0.36
    static let line = 0.22
}

private struct GreenHeaderButtonModifier: ViewModifier {
    let isOn: Bool
    let padding: CGFloat
    
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modeWithGreenHeader) private var mode
    @Environment(\.isInSidebar) private var isInSidebar
    
    func body(content: Content) -> some View {
        // Without glass, so before iOS 26 and in the side bar of an iPad, the system's own buttons have no circles either.
        if mode != nil, !isInSidebar, Compound.supportsGlass {
            content
                .menuStyle(.button)
                .buttonStyle(GreenHeaderButtonStyle(isOn: isOn, padding: padding))
        } else {
            content
                .environment(\.colorScheme, mode == nil ? colorScheme : .dark) // The side bar doesn't pass on the header's own.
        }
    }
}

private struct GreenHeaderButtonStyle: ButtonStyle {
    let isOn: Bool
    let padding: CGFloat
    
    @Environment(\.isEnabled) private var isEnabled
    
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .opacity(isEnabled ? 1 : 0.6)
            .padding(.horizontal, padding)
            .frame(minWidth: BackArrow.size, minHeight: BackArrow.size)
            .fixedSize(horizontal: true, vertical: false) // On a narrow screen the room's name gets shorter instead.
            .background { LighterCapsule(white: configuration.isPressed ? White.pressed : isOn ? White.isOn : White.button) }
            .contentShape(.capsule)
            .padding(.horizontal, -4) // Without glass, iOS leaves more space beside a button.
    }
}

@available(iOS 26, *)
private struct GreenHeaderCapsuleModifier: ViewModifier {
    @Environment(\.modeWithGreenHeader) private var mode
    @State private var isPressed = false
    
    func body(content: Content) -> some View {
        if mode != nil {
            content
                .background { LighterCapsule(white: isPressed ? White.pressed : White.button) }
                // Only for the look while it's held. With a gesture of its own here, a tap wouldn't open the details any more.
                .onLongPressGesture(minimumDuration: 60) { } onPressingChanged: { isPressed = $0 }
        } else {
            content
                .glassEffect(.regular.interactive())
        }
    }
}

private struct LighterCapsule: View {
    let white: Double
    
    @Environment(\.displayScale) private var displayScale
    
    var body: some View {
        Capsule()
            .fill(.white.opacity(white))
            .strokeBorder(.white.opacity(White.line), lineWidth: 1 / displayScale)
    }
}

private struct WithoutGlass<Item: ToolbarContent>: ToolbarContent {
    let item: Item
    
    @Environment(\.modeWithGreenHeader) private var mode
    
    var body: some ToolbarContent {
        item.backportSharedBackgroundVisibility(mode == nil ? .automatic : .hidden)
    }
}

private struct OwnModeModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modeWithGreenHeader) private var mode
    
    func body(content: Content) -> some View {
        content.environment(\.colorScheme, mode ?? colorScheme)
    }
}

// MARK: - Back arrow

/// Gives the system's back button the same lighter circle.
///
/// iOS always draws glass behind its arrow, also when it's told to hide it. But the arrow can be a picture of our own, and this one
/// covers the glass. It's still the system's button, with its menu, its label for VoiceOver and the swipe back.
private struct BackArrow: UIViewControllerRepresentable {
    static let size: CGFloat = 44
    
    let header: UIColor
    
    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }
    
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.header = header
    }
    
    final class Controller: UIViewController {
        var header: UIColor? {
            didSet {
                guard header != oldValue else { return }
                arrow = header.map(picture)
                showArrow()
            }
        }
        
        private var arrow: UIImage?
        private var observation: NSKeyValueObservation?
        private var isShowingArrow = false
        
        private var screen: UIViewController? {
            var controller: UIViewController? = self
            while let current = controller, !(current.parent is UINavigationController) { controller = current.parent }
            return controller
        }
        
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            showArrow()
            // SwiftUI makes a new appearance when the mode changes, for example.
            observation = screen?.navigationItem.observe(\.standardAppearance) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.appearanceChanged() } // UIKit only changes it on the main thread.
            }
        }
        
        private func appearanceChanged() {
            guard !isShowingArrow else { return } // Otherwise our own change would start the next one, without end.
            Task { showArrow() } // SwiftUI may change the other appearances after this one.
        }
        
        /// SwiftUI has made the header's appearance for this screen only, so other screens keep their arrow.
        private func showArrow() {
            guard let arrow, let item = screen?.navigationItem else { return }
            isShowingArrow = true
            defer { isShowingArrow = false }
            
            for keyPath in [\UINavigationItem.standardAppearance, \.scrollEdgeAppearance, \.compactAppearance, \.compactScrollEdgeAppearance] {
                guard let appearance = item[keyPath: keyPath], appearance.backIndicatorImage !== arrow,
                      let appearance = appearance.copy() as? UINavigationBarAppearance else { continue }
                appearance.setBackIndicatorImage(arrow, transitionMaskImage: arrow)
                item[keyPath: keyPath] = appearance
            }
        }
        
        private func picture(on header: UIColor) -> UIImage {
            let bounds = CGRect(x: 0, y: 0, width: BackArrow.size, height: BackArrow.size)
            let symbol = UIImage(systemSymbol: .chevronLeft, withConfiguration: UIImage.SymbolConfiguration(pointSize: 21, weight: .medium)).withTintColor(.white)
            return UIGraphicsImageRenderer(bounds: bounds).image { context in
                let line = 1 / context.cgContext.ctm.a
                let circle = UIBezierPath(ovalIn: bounds)
                header.setFill()
                circle.fill()
                UIColor(white: 1, alpha: White.button).setFill()
                circle.fill()
                let edge = UIBezierPath(ovalIn: bounds.insetBy(dx: line / 2, dy: line / 2))
                edge.lineWidth = line
                UIColor(white: 1, alpha: White.line).setStroke()
                edge.stroke()
                symbol.draw(at: CGPoint(x: bounds.midX - symbol.size.width / 2 - 1, y: bounds.midY - symbol.size.height / 2))
            }
            .withRenderingMode(.alwaysOriginal)
            .imageFlippedForRightToLeftLayoutDirection()
        }
    }
}

// MARK: - Previews

struct GreenHeader_Previews: PreviewProvider {
    static var previews: some View {
        ElementNavigationStack {
            Color.compound.bgCanvasDefault
                .navigationTitle("SENS")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button { } label: { CompoundIcon(\.plus) }
                            .greenHeaderButton()
                        Button { } label: { CompoundIcon(\.filter) }
                            .greenHeaderButton(isOn: true)
                        Button { } label: { CompoundIcon(\.videoCallSolid) }
                            .greenHeaderButton()
                            .disabled(true)
                    }
                    .withoutGlassInGreenHeader()
                }
                .greenHeader()
        }
        .previewDisplayName("Buttons")
        
        NavigationStack(path: .constant([0])) {
            Color.compound.bgCanvasDefault
                .navigationDestination(for: Int.self) { _ in
                    room
                }
        }
        .previewDisplayName("Room")
    }
    
    private static var room: some View {
        Color.compound.bgCanvasDefault
            .toolbarRole(RoomHeaderView.toolbarRole)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    RoomHeaderView(roomName: "Cluj",
                                   roomAvatar: .room(id: "1", name: "Cluj", avatarURL: nil),
                                   dmRecipientDetails: .init(verification: .verificationViolation),
                                   mediaProvider: MediaProviderMock(.init())) { }
                }
                
                ToolbarItem(placement: .primaryAction) {
                    JoinCallButton(isVoiceCall: false) { }
                }
                .withoutGlassInGreenHeader()
            }
            .greenHeader()
    }
}
