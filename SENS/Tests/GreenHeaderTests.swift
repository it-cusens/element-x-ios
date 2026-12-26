//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import SwiftUI
import Testing

/// Checks the picture that covers the system's dark glass behind the arrow for going back. A new version of iOS could change how it's set.
struct GreenHeaderTests {
    @Test("A green header has our back arrow, also after a change to the dark mode")
    @available(iOS 26, *)
    func greenHeader() async throws {
        let screen = try PushedScreen(isGreen: true)
        let lightArrow = try #require(await screen.arrow { $0.isOurs })
        
        screen.window.overrideUserInterfaceStyle = .dark
        let darkArrow = try #require(await screen.arrow { $0.isOurs && $0 !== lightArrow })
        #expect(lightArrow.pngData() != darkArrow.pngData())
    }
    
    @Test("Other screens keep the system's back arrow")
    @available(iOS 26, *)
    func otherHeader() async throws {
        let screen = try PushedScreen(isGreen: false)
        try #require(await screen.waitUntil { screen.navigationItem != nil })
        #expect(await screen.arrow { $0.isOurs } == nil)
    }
}

private final class PushedScreen {
    let window: UIWindow
    
    var navigationItem: UINavigationItem? {
        guard let controller = window.rootViewController?.navigationControllerInside, controller.viewControllers.count > 1 else { return nil }
        return controller.topViewController?.navigationItem
    }
    
    init(isGreen: Bool) throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = UIHostingController(rootView: Screens(isGreen: isGreen))
        window.isHidden = false
    }
    
    isolated deinit {
        window.isHidden = true
    }
    
    /// The picture for the arrow, as soon as it's the expected one, or `nil` if that doesn't happen within a second.
    func arrow(where isExpected: (UIImage) -> Bool) async -> UIImage? {
        var arrow: UIImage? {
            navigationItem?.standardAppearance?.backIndicatorImage
        }
        return await waitUntil { arrow.map(isExpected) ?? false } ? arrow : nil
    }
    
    func waitUntil(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<50 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }
}

private struct Screens: View {
    let isGreen: Bool
    
    var body: some View {
        NavigationStack(path: .constant([0])) {
            Color.clear
                .navigationDestination(for: Int.self) { _ in
                    if isGreen {
                        Color.clear.greenHeader()
                    } else {
                        Color.clear.toolbarBackground(.visible, for: .navigationBar)
                    }
                }
        }
    }
}

private extension UIViewController {
    var navigationControllerInside: UINavigationController? {
        self as? UINavigationController ?? children.lazy.compactMap(\.navigationControllerInside).first
    }
}

private extension UIImage {
    /// The system's arrow is narrower than the button.
    var isOurs: Bool {
        size == CGSize(width: 44, height: 44)
    }
}
