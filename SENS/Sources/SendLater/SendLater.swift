//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// "Send later" on one screen: in a room, between its composer and the messages that the server keeps, or in the settings with
/// the planned messages of all rooms.
@Observable final class SendLater {
    let planned: PlannedMessages
    var isChoosingTime = false
    var isShowingMessages = false
    
    private let room: JoinedRoomProxyProtocol?
    private let composer: ComposerToolbarViewModelProtocol?
    private let userIndicatorController: UserIndicatorControllerProtocol
    
    /// Set while the composer hands over a message for later.
    @ObservationIgnored private var chosenDate: Date?
    /// The planned message whose text the composer gets when the list has closed.
    @ObservationIgnored private var messageForComposer: PlannedMessage?
    /// The planned message whose text the composer last got.
    @ObservationIgnored private var messageInComposer: PlannedMessage?
    /// Whether the server hasn't answered to a change yet.
    @ObservationIgnored private var isChanging = false
    
    var messages: [PlannedMessage] {
        planned.messages.filter { room == nil || $0.roomID == room?.id }
    }
    
    /// Whether the room shows a composer.
    var canChangeText: Bool {
        guard let composer, let info = room?.infoPublisher.value else { return false }
        return composer.context.viewState.canSend && info.successor == nil && info.powerLevels?.canOwnUserSendMessage(isEncrypted: info.isEncrypted) != false
    }
    
    init(_ planned: PlannedMessages, room: JoinedRoomProxyProtocol? = nil, composer: ComposerToolbarViewModelProtocol? = nil,
         userIndicatorController: UserIndicatorControllerProtocol) {
        self.planned = planned
        self.room = room
        self.composer = composer
        self.userIndicatorController = userIndicatorController
    }
    
    func load() async {
        // An encrypted room only shows what was planned before it was encrypted.
        guard room?.infoPublisher.value.isEncrypted != true || !messages.isEmpty else { return }
        await planned.load()
    }
    
    // MARK: - Composer
    
    /// Whether what's in the composer can go out later. Replies can't: the message they answer can be gone by then. Neither can
    /// messages in an encrypted room, and ``PlannedMessages`` says why.
    func isOffered(for composer: ComposerToolbarViewState) -> Bool {
        planned.longestDelay != nil && composer.composerMode == .default && room?.infoPublisher.value.isKnownUnencrypted == true
    }
    
    func chooseTime() {
        composer?.context.presendCallback?() // Takes the keyboard's last correction, as Element does before it sends.
        isChoosingTime = true
    }
    
    func send(at date: Date) {
        chosenDate = date
        composer?.context.send(viewAction: .sendMessage) // Comes back through `takes`.
        chosenDate = nil
    }
    
    /// Keeps a message from being sent now if it's meant for later, or if it's a planned one with a new text.
    func takes(_ action: ComposerToolbarViewModelAction) -> Bool {
        guard let room, case .sendMessage(let text, let html, let mode, let mentions) = action else { return false }
        // The text stays in the composer until the server has answered, and a keyboard can send it again.
        guard !isChanging else { return true }
        let content = PlannedMessage.Content(text: text, html: html, mentions: mentions)
        
        if let chosenDate {
            clearComposer { [planned] in try await planned.plan(content, roomID: room.id, date: chosenDate) }
        } else if let messageInComposer, mode == messageInComposer.composerMode {
            clearComposer { [planned] in try await planned.replace(messageInComposer, content: content) }
        } else {
            return false
        }
        return true
    }
    
    // MARK: - Planned messages
    
    /// Closes the list. The composer gets the text once the list is gone, because the keyboard wouldn't come up under it.
    func changeText(of message: PlannedMessage) {
        messageForComposer = message
        isShowingMessages = false
    }
    
    /// Puts the text into the composer, like Element does to edit a message.
    func messagesDidClose() {
        guard let message = messageForComposer else { return }
        messageForComposer = nil
        guard !isInComposer(message) else { return } // What the member has typed stays.
        messageInComposer = message
        composer?.process(timelineAction: .setMode(mode: message.composerMode))
        composer?.process(timelineAction: .setText(plainText: message.content.text, htmlText: message.content.formattedBody))
    }
    
    func changeTime(of message: PlannedMessage, to date: Date) async {
        guard date != message.date else { return }
        var new: PlannedMessage?
        guard await attempt({ new = try await planned.replace(message, date: date) }), let new, isInComposer(message) else { return }
        messageInComposer = new
        composer?.process(timelineAction: .setMode(mode: new.composerMode)) // Leaves the text alone.
    }
    
    func cancel(_ message: PlannedMessage) async {
        guard await attempt({ try await planned.cancel(message) }), isInComposer(message) else { return }
        composer?.process(timelineAction: .clear)
    }
    
    // MARK: - Private
    
    /// Makes a change with the message in the composer. It stays there if the change fails.
    private func clearComposer(after change: @escaping () async throws -> Void) {
        Task {
            guard await attempt(change) else { return }
            composer?.process(timelineAction: .clear)
        }
    }
    
    private func isInComposer(_ message: PlannedMessage) -> Bool {
        composer?.context.viewState.composerMode == message.composerMode
    }
    
    /// Covers the screen until the server has answered.
    private func attempt(_ change: () async throws -> Void) async -> Bool {
        guard !isChanging else { return false }
        isChanging = true
        defer { isChanging = false }
        
        let indicatorID = "SendLater"
        userIndicatorController.submitIndicator(UserIndicator(id: indicatorID, type: .modal, title: L10n.commonLoading, persistent: true))
        defer { userIndicatorController.retractIndicatorWithId(indicatorID) }
        
        do {
            try await change()
            return true
        } catch {
            MXLog.error("[SENS] Can't change the planned messages: \(error)")
            userIndicatorController.submitIndicator(UserIndicator(title: SendLaterTexts[textKey(for: error)], icon: \.close))
            return false
        }
    }
    
    private func textKey(for error: Error) -> String {
        switch error {
        case PlannedMessages.Failure.mayNotWrite, MemberRequests.Failure.status(403): "send_later_may_not_write"
        case PlannedMessages.Failure.roomIsEncrypted: "send_later_encrypted"
        case PlannedMessages.Failure.timeHasPassed: "send_later_time_passed"
        case PlannedMessages.Failure.noLongerPlanned: "send_later_no_longer_planned"
        case PlannedMessages.Failure.oldOneMayRemain: "send_later_old_one_may_remain"
        case MemberRequests.Failure.status(429): "send_later_too_many" // Too many requests, or 100 planned messages.
        default: "send_later_failed"
        }
    }
}

// MARK: - Content

private extension PlannedMessage {
    /// Element's own way to edit a message that has no event ID yet.
    var composerMode: ComposerMode {
        .edit(originalEventOrTransactionID: .transactionID(id), type: .default)
    }
}

extension PlannedMessage.Content {
    private static let emotePrefix = "/me "
    
    /// The same content that Element gives a message when it sends it now (`TimelineProxy.buildMessageContentFor`).
    init(text: String, html: String?, mentions: IntentionalMentions) {
        let isEmote = text.hasPrefix(Self.emotePrefix)
        func withoutPrefix(_ text: String) -> String {
            isEmote ? String(text.dropFirst(Self.emotePrefix.count)) : text
        }
        
        let body = withoutPrefix(text)
        let formattedBody = html.map(withoutPrefix) ?? Self.html(fromMarkdown: body)
        self.init(type: isEmote ? "m.emote" : "m.text",
                  body: body,
                  format: formattedBody.map { _ in "org.matrix.custom.html" },
                  formattedBody: formattedBody,
                  mentions: .init(userIDs: mentions.userIDs.isEmpty ? nil : mentions.userIDs.sorted(), room: mentions.atRoom ? true : nil))
    }
    
    /// What the member typed.
    var text: String {
        type == "m.emote" ? Self.emotePrefix + body : body
    }
    
    /// The library doesn't hand out the HTML of a message, only that of a caption. It's made the same way.
    private static func html(fromMarkdown markdown: String) -> String? {
        guard case .mediaCaption(_, let formattedCaption, _) = createCaptionEdit(caption: markdown, formattedCaption: nil, mentions: nil) else { return nil }
        return formattedCaption?.body
    }
}

// MARK: - Times

nonisolated extension ClosedRange<Date> {
    /// The times that a message can be planned for, in whole minutes.
    static func plannable(longestDelay: TimeInterval, from now: Date = .now) -> Self {
        let latest = now.addingTimeInterval(longestDelay - 30).roundedToMinute // Never later than the server allows.
        return Swift.min(now.addingTimeInterval(90).roundedToMinute, latest)...latest
    }
    
    /// Eight in the morning, because people plan most messages in the evening.
    func suggestedDate(calendar: Calendar = .current) -> Date {
        guard let morning = calendar.nextDate(after: lowerBound, matching: DateComponents(hour: 8, minute: 0), matchingPolicy: .nextTime) else { return upperBound }
        return Swift.min(morning, upperBound)
    }
}
