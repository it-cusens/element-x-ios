//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// Leads to our IT team before sign-in, where members can't ask for help in the chat.
struct HelpButton: View {
    let topic: HelpTopic
    @State private var isOfferingHelp = false
    
    var body: some View {
        Button(String(localized: "need_help", table: "Help")) { isOfferingHelp = true }
            .buttonStyle(.compound(.tertiary))
            .offersHelp(isPresented: $isOfferingHelp) { topic }
    }
}

extension View {
    /// Adds the help button to the navigation bar.
    func helpButton(placement: ToolbarItemPlacement, topic: @escaping () -> HelpTopic) -> some View {
        modifier(HelpToolbarModifier(placement: placement, topic: topic))
    }
    
    /// Shows the address first, because the phone may have no mail app that's set up.
    fileprivate func offersHelp(isPresented: Binding<Bool>, topic: @escaping () -> HelpTopic) -> some View {
        alert(Text("need_help", tableName: "Help"), isPresented: isPresented) {
            Button(String(localized: "write_mail", table: "Help")) { HelpMail.open(about: topic()) }
            Button(String(localized: "open_guide", table: "Help")) { UIApplication.shared.open(SENSConfiguration.lockedOutGuideURL) }
            Button(L10n.actionCancel, role: .cancel) { }
        } message: {
            Text(String(format: String(localized: "help_message", table: "Help"), SENSConfiguration.helpAddress))
        }
    }
}

private struct HelpToolbarModifier: ViewModifier {
    let placement: ToolbarItemPlacement
    let topic: () -> HelpTopic
    @State private var isOfferingHelp = false
    
    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: placement) {
                    Button(String(localized: "help", table: "Help")) { isOfferingHelp = true }
                }
            }
            .offersHelp(isPresented: $isOfferingHelp, topic: topic)
    }
}

// MARK: - Element's screens

extension CoordinatorProtocol {
    /// The same screen with our help button, until the phone is confirmed. After that, members can ask in the chat.
    func withHelp(for userSession: UserSessionProtocol) -> CoordinatorProtocol {
        let state = userSession.sessionSecurityStatePublisher
        return state.value.verificationState == .verified ? self : withHelp { .confirming(state.value.verificationState) }
    }
    
    func withHelp(topic: @escaping () -> HelpTopic) -> CoordinatorProtocol {
        CoordinatorWithHelp(coordinator: self, topic: topic)
    }
}

private final class CoordinatorWithHelp: CoordinatorProtocol, CustomStringConvertible {
    private let coordinator: CoordinatorProtocol
    private let topic: () -> HelpTopic
    
    /// The name of Element's screen, because the log says which one is shown.
    var description: String { "\(coordinator)" }
    
    init(coordinator: CoordinatorProtocol, topic: @escaping () -> HelpTopic) {
        self.coordinator = coordinator
        self.topic = topic
    }
    
    func start() {
        coordinator.start()
    }
    
    func stop() {
        coordinator.stop()
    }
    
    func toPresentable() -> AnyView {
        AnyView(coordinator.toPresentable().helpButton(placement: .primaryAction, topic: topic))
    }
}
