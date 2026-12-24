//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import SwiftUI

/// Makes an event card, or changes or cancels one.
@Observable
final class EventForm: Identifiable {
    enum AlertType {
        case cancelling
        case discarding
        case notSent
    }
    
    /// The card that the member changes.
    struct Original {
        let eventID: String
        let card: EventCard
        /// The others who said that they're coming.
        let comingUserIDs: [String]
    }
    
    let original: Original?
    /// A meeting can't be moved into the past, but one that has begun can still be changed.
    let startRange: PartialRangeFrom<Date>
    /// Whether most members of this conversation can only read, so that they can't answer either.
    let isForReaders: Bool
    var draft: EventDraft
    var alertInfo: AlertInfo<AlertType>?
    private(set) var isSending = false
    private(set) var isFinished = false
    
    private let unchangedDraft: EventDraft
    private let events: EventCards
    private let roomID: String
    
    var hasChanges: Bool {
        draft != unchangedDraft
    }
    
    var canSend: Bool {
        !isSending && hasChanges && draft.card != nil
    }
    
    init(events: EventCards, roomID: String, original: Original? = nil, isForReaders: Bool = false) {
        self.events = events
        self.roomID = roomID
        self.original = original
        self.isForReaders = isForReaders
        unchangedDraft = original.map { EventDraft($0.card) } ?? EventDraft()
        draft = unchangedDraft
        startRange = min(original?.card.start ?? .now, .now)...
    }
    
    func send() async {
        guard canSend, let card = draft.card else { return }
        await send(card)
    }
    
    /// Closes the form, and asks first if something would be lost.
    func close() {
        guard hasChanges else {
            isFinished = true
            return
        }
        alertInfo = AlertInfo(id: .discarding,
                              title: EventTexts["event_discard_question"],
                              primaryButton: .init(title: EventTexts["event_discard_keep"], role: .cancel, action: nil),
                              secondaryButton: .init(title: L10n.actionDiscard, role: .destructive) { [weak self] in self?.isFinished = true })
    }
    
    func askToCancel() {
        alertInfo = AlertInfo(id: .cancelling,
                              title: EventTexts["event_cancel_question"],
                              message: EventTexts["event_cancel_message"],
                              primaryButton: .init(title: EventTexts["event_cancel_keep"], role: .cancel, action: nil),
                              secondaryButton: .init(title: EventTexts["event_cancel"], role: .destructive) { [weak self] in
                                  Task { await self?.cancelEvent() }
                              })
    }
    
    func cancelEvent() async {
        guard !isSending, var card = original?.card else { return }
        card.isCancelled = true
        await send(card)
    }
    
    private func send(_ card: EventCard) async {
        isSending = true
        defer { isSending = false }
        
        do {
            if let original {
                try await events.change(original.eventID, from: original.card, to: card, mentioning: original.comingUserIDs, roomID: roomID)
            } else {
                try await events.send(card, roomID: roomID)
            }
            isFinished = true
        } catch {
            MXLog.error("[SENS] Can't send the event: \(error)")
            // A new event would be there twice. A change can be sent again.
            alertInfo = AlertInfo(id: .notSent,
                                  title: L10n.commonSomethingWentWrong,
                                  message: EventTexts[original == nil ? "event_not_sent" : "event_change_not_sent"])
        }
    }
}

extension EventForm {
    /// The form for changing the card in a poll. There's none for ordinary polls.
    convenience init?(changing poll: Poll, eventID: String, clientProxy: ClientProxyProtocol, roomID: String) {
        guard let card = poll.eventCard else { return nil }
        let coming = poll.votes[EventCard.Answer.coming.rawValue] ?? []
        self.init(events: clientProxy.eventCards,
                  roomID: roomID,
                  original: .init(eventID: eventID, card: card, comingUserIDs: coming.filter { $0 != clientProxy.userID }))
    }
}
