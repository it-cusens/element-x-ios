//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// Sends what's in the composer of a room as an announcement that asks its readers to confirm it.
@Observable final class AnnouncementComposer {
    var alertInfo: AlertInfo<AlertType>?
    
    enum AlertType {
        case explanation, notSent, onlyAnnounced
    }
    
    private let confirmations: ReadConfirmations
    private let room: JoinedRoomProxyProtocol
    private let composer: ComposerToolbarViewModelProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    private let showNewestMessage: () -> Void
    
    /// Set while the composer hands over an announcement.
    @ObservationIgnored private var isAnnouncing = false
    /// Whether the server hasn't answered yet.
    @ObservationIgnored private var isSending = false
    
    init(_ confirmations: ReadConfirmations, room: JoinedRoomProxyProtocol, composer: ComposerToolbarViewModelProtocol,
         userIndicatorController: UserIndicatorControllerProtocol, showNewestMessage: @escaping () -> Void) {
        self.confirmations = confirmations
        self.room = room
        self.composer = composer
        self.userIndicatorController = userIndicatorController
        self.showNewestMessage = showNewestMessage
    }
    
    /// Whether what's in the composer can be an announcement. Replies and changes to a message can't.
    func isOffered(for composer: ComposerToolbarViewState) -> Bool {
        composer.composerMode == .default && room.infoPublisher.value.offersReadConfirmation
    }
    
    /// Says what the readers will see before anything is sent.
    func explain() {
        composer.context.presendCallback?() // Takes the keyboard's last correction, as Element does before it sends.
        alertInfo = .readConfirmation(id: .explanation, message: "ask_message", buttonTitle: "ask_and_send") { [weak self] in self?.send() }
    }
    
    func send() {
        isAnnouncing = true
        composer.context.send(viewAction: .sendMessage) // Comes back through `takes`.
        isAnnouncing = false
    }
    
    /// Keeps a message from being sent as always if it's an announcement.
    func takes(_ action: ComposerToolbarViewModelAction) -> Bool {
        guard case .sendMessage(let text, let html, _, let mentions) = action else { return false }
        // The text stays in the composer until the server has answered, and a keyboard can send it again.
        guard !isSending else { return true }
        guard isAnnouncing else { return false }
        isSending = true
        Task { await announce(.init(text: text, html: html, mentions: mentions)) }
        return true
    }
    
    // MARK: - Private
    
    private func announce(_ content: PlannedMessage.Content) async {
        defer { isSending = false }
        
        do {
            try await userIndicatorController.coverScreen { try await confirmations.announce(content, roomID: room.id) }
            composer.process(timelineAction: .clear)
            showNewestMessage()
        } catch ReadConfirmations.Failure.onlyAnnounced {
            composer.process(timelineAction: .clear) // Otherwise the member would send the announcement twice.
            showNewestMessage()
            alertInfo = .onlyAnnounced
        } catch {
            MXLog.error("[SENS] Can't send the announcement: \(error)")
            alertInfo = .notSent
        }
    }
}

extension UserIndicatorControllerProtocol {
    /// Covers the screen until the server has answered.
    func coverScreen(while action: () async throws -> Void) async throws {
        let id = "ReadConfirmation"
        submitIndicator(UserIndicator(id: id, type: .modal, title: L10n.commonLoading, persistent: true))
        defer { retractIndicatorWithId(id) }
        try await action()
    }
}

extension AlertInfo {
    /// Says what asking for confirmations does, above all who can see them.
    /// - Parameters:
    ///   - id: The type of the alert.
    ///   - message: The key of the text that says where the button will be.
    ///   - buttonTitle: The key of the title.
    ///   - action: Asks for the confirmations.
    static func readConfirmation(id: T, message: String, buttonTitle: String, action: @escaping () -> Void) -> Self {
        .init(id: id,
              title: ConfirmationTexts["ask_question"],
              message: String(format: ConfirmationTexts[message], ConfirmationTexts["have_read"]),
              primaryButton: .init(title: ConfirmationTexts[buttonTitle], action: action),
              secondaryButton: .init(title: L10n.actionCancel, role: .cancel, action: nil))
    }
}

private extension AlertInfo<AnnouncementComposer.AlertType> {
    /// Says how to ask for the confirmations once more.
    static var onlyAnnounced: Self {
        .init(id: .onlyAnnounced,
              title: ConfirmationTexts["only_announced"],
              message: String(format: ConfirmationTexts["only_announced_message"], ConfirmationTexts["have_read"], ConfirmationTexts["ask"]))
    }
    
    /// Asks to look first, because the server can have the message although its answer got lost.
    static var notSent: Self {
        .init(id: .notSent, title: ConfirmationTexts["failed"], message: ConfirmationTexts["not_sent"])
    }
}

// MARK: - In a room

extension View {
    /// Lets the composer of this room ask for confirmations.
    func announces(with composer: AnnouncementComposer) -> some View {
        modifier(AnnouncementModifier(composer: composer))
    }
}

private struct AnnouncementModifier: ViewModifier {
    @Bindable var composer: AnnouncementComposer
    
    func body(content: Content) -> some View {
        content
            .environment(composer)
            .alert(item: $composer.alertInfo)
    }
}

/// "Ask people to confirm" in the menu beside the composer, for the message in it. There's none in threads.
struct ReadConfirmationButton: View {
    let composer: ComposerToolbarViewState
    
    @Environment(AnnouncementComposer.self) private var announcementComposer: AnnouncementComposer?
    
    var body: some View {
        if let announcementComposer, announcementComposer.isOffered(for: composer) {
            Button { announcementComposer.explain() } label: {
                Label(ConfirmationTexts["ask"], icon: \.checkCircle)
            }
            .disabled(composer.sendButtonDisabled)
        }
    }
}

// MARK: - Previews

struct AnnouncementComposer_Previews: PreviewProvider {
    static var previews: some View {
        preview(.readConfirmation(id: .explanation, message: "ask_message", buttonTitle: "ask_and_send") { })
            .previewDisplayName("For a new message")
        preview(.readConfirmation(id: .explanation, message: "ask_message_older", buttonTitle: "ask_now") { })
            .previewDisplayName("For an older message")
        preview(.onlyAnnounced)
            .previewDisplayName("Only announced")
        preview(.notSent)
            .previewDisplayName("Not sent")
    }
    
    private static func preview(_ alertInfo: AlertInfo<AnnouncementComposer.AlertType>) -> some View {
        Color.compound.bgCanvasDefault.alert(item: .constant(alertInfo))
    }
}
