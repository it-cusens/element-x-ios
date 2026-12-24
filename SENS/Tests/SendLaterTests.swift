//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
@testable import ElementX
import Foundation
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing
import WysiwygComposer

final class SendLaterTests {
    private let room = "!room:example.com"
    private let planned: PlannedMessages
    private let composer: ComposerToolbarViewModel
    private let sendLater: SendLater
    private let userIndicatorController = UserIndicatorControllerMock()
    private var sentNow: [String] = []
    private var cancellables: Set<AnyCancellable> = []
    
    private var text: String {
        composer.context.plainComposerText.string
    }
    
    init() {
        PlanningServer.reset()
        let client = ClientSDKMock(.init())
        client.deviceIdReturnValue = PlanningServer.deviceID
        client.getRoomRoomIdClosure = { RoomSDKMock(id: $0, powerLevels: RoomPowerLevelsSDKMock()) }
        planned = PlannedMessages(client: client, urlSession: PlanningServer.urlSession)
        composer = ComposerToolbarViewModel(roomProxy: JoinedRoomProxyMock(.init()),
                                            wysiwygViewModel: WysiwygComposerViewModel(),
                                            completionSuggestionService: CompletionSuggestionServiceMock(configuration: .init()),
                                            mediaProvider: MediaProviderMock(.init()),
                                            mentionDisplayHelper: ComposerMentionDisplayHelper.mock,
                                            userSettings: .mock(),
                                            analyticsService: AnalyticsServiceMock(.init()),
                                            composerDraftService: ComposerDraftServiceMock(.init()))
        sendLater = SendLater(planned, room: JoinedRoomProxyMock(.init(id: room, isEncrypted: false)), composer: composer,
                              userIndicatorController: userIndicatorController)
        
        // As in RoomScreenCoordinator.
        composer.actions
            .sink { [weak self] action in
                guard let self, !sendLater.takes(action), case .sendMessage(let text, _, _, _) = action else { return }
                sentNow.append(text)
            }
            .store(in: &cancellables)
    }
    
    isolated deinit {
        PlanningServer.reset()
    }
    
    // MARK: - Composer
    
    @Test("A message with a chosen time is planned, and the next one is sent as always")
    func send() async throws {
        write("Bună dimineața")
        try await waitForCleared { sendLater.send(at: .now + 3600) }
        #expect(planned.messages.map(\.content?.body) == ["Bună dimineața"])
        #expect(planned.messages.map(\.roomID) == [room])
        #expect(sentNow.isEmpty)
        
        write("Salut")
        composer.context.send(viewAction: .sendMessage)
        #expect(sentNow == ["Salut"])
        #expect(planned.messages.count == 1)
    }
    
    @Test("A message that can't be planned stays in the composer")
    func sendOffline() async throws {
        PlanningServer.isDown = true
        write("Bună dimineața")
        try await waitForAnswer { sendLater.send(at: .now + 3600) }
        #expect(text == "Bună dimineața")
        #expect(planned.messages.isEmpty)
        #expect(sentNow.isEmpty)
        #expect(userIndicatorController.submitIndicatorDelayReceivedArguments?.indicator.title == SendLaterTexts["send_later_failed"])
    }
    
    @Test("Each reason has its own text", arguments: [
        (ClientError.MatrixApi(kind: .forbidden, code: "M_FORBIDDEN", msg: "", details: nil), "send_later_may_not_write"),
        (.MatrixApi(kind: .limitExceeded(retryAfterMs: nil), code: "M_LIMIT_EXCEEDED", msg: "", details: nil), "send_later_too_many"),
        (.Generic(msg: "", details: nil), "send_later_not_planned")
    ])
    func sendRefused(error: ClientError, key: String) async throws {
        PlanningServer.refusal = error
        write("Bună dimineața")
        try await waitForAnswer { sendLater.send(at: .now + 3600) }
        #expect(userIndicatorController.submitIndicatorDelayReceivedArguments?.indicator.title == SendLaterTexts[key])
        #expect(text == "Bună dimineața")
    }
    
    @Test("Sending again before the server has answered does nothing")
    func sendTwice() async throws {
        write("Salut")
        let date = Date.now + 3600
        try await waitForCleared {
            PlanningServer.onPlan = { [composer] in composer.context.send(viewAction: .sendMessage) }
            sendLater.send(at: date)
            sendLater.send(at: date)
        }
        #expect(planned.messages.count == 1)
        #expect(PlanningServer.bodies == ["Salut"])
        #expect(sentNow.isEmpty)
    }
    
    @Test("A new text replaces the planned message")
    func changeText() async throws {
        let message = try await planned.plan(.init(body: "Salut"), roomID: room, date: .now + 3600)
        sendLater.isShowingMessages = true
        sendLater.changeText(of: message)
        #expect(!sendLater.isShowingMessages)
        #expect(text.isEmpty)
        
        sendLater.messagesDidClose()
        #expect(text == "Salut")
        #expect(composer.context.viewState.composerMode.isEdit)
        
        write("Bună")
        try await waitForCleared { composer.context.send(viewAction: .sendMessage) }
        #expect(planned.messages.map(\.content?.body) == ["Bună"])
        #expect(planned.messages.map(\.date) == [message.date])
        #expect(composer.context.viewState.composerMode == .default)
        #expect(sentNow.isEmpty)
        
        sendLater.messagesDidClose()
        #expect(text.isEmpty)
    }
    
    @Test("A new time keeps the text that the member is changing")
    func changeTimeWhileChangingText() async throws {
        let message = try await planned.plan(.init(body: "Salut"), roomID: room, date: .now + 3600)
        sendLater.changeText(of: message)
        sendLater.messagesDidClose()
        write("Bună")
        
        await sendLater.changeTime(of: message, to: message.date + 3600)
        #expect(planned.messages.map(\.content?.body) == ["Salut"])
        #expect(planned.messages.map(\.date) == [message.date + 3600])
        #expect(text == "Bună")
        
        try await waitForCleared { composer.context.send(viewAction: .sendMessage) }
        #expect(planned.messages.map(\.content?.body) == ["Bună"])
        #expect(planned.messages.map(\.date) == [message.date + 3600])
    }
    
    @Test("Cancelling a message also ends the change of its text")
    func cancelWhileChangingText() async throws {
        let message = try await planned.plan(.init(body: "Salut"), roomID: room, date: .now + 3600)
        sendLater.changeText(of: message)
        sendLater.messagesDidClose()
        #expect(text == "Salut")
        
        await sendLater.cancel(message)
        #expect(planned.messages.isEmpty)
        #expect(text.isEmpty)
        #expect(composer.context.viewState.composerMode == .default)
    }
    
    @Test("Only a new message can go out later, and only once the server says that it does that")
    func offer() async {
        #expect(!sendLater.isOffered(for: composer.context.viewState))
        await planned.load()
        #expect(sendLater.isOffered(for: composer.context.viewState))
        
        composer.process(timelineAction: .setMode(mode: .edit(originalEventOrTransactionID: .eventID("$message"), type: .default)))
        #expect(!sendLater.isOffered(for: composer.context.viewState))
    }
    
    @Test("A room shows its own messages, the settings show all")
    func messages() async throws {
        try await planned.plan(.init(body: "Salut"), roomID: room, date: .now + 3600)
        try await planned.plan(.init(body: "Bună"), roomID: "!other:example.com", date: .now + 7200)
        #expect(sendLater.messages.map(\.content?.body) == ["Salut"])
        #expect(SendLater(planned, userIndicatorController: userIndicatorController).messages.map(\.content?.body) == ["Salut", "Bună"])
    }
    
    // MARK: - Content
    
    @Test("A planned message looks like one that is sent now")
    func content() {
        let mentions = IntentionalMentions(userIDs: ["@bob:example.com", "@ana:example.com"], atRoom: true)
        let markdown = PlannedMessage.Content(text: "Azi la **18:00**", html: nil, mentions: mentions)
        #expect(markdown == .init(body: "Azi la **18:00**", format: "org.matrix.custom.html", formattedBody: "Azi la <strong>18:00</strong>",
                                  mentions: .init(userIDs: ["@ana:example.com", "@bob:example.com"], room: true)))
        
        let plain = PlannedMessage.Content(text: "Azi la 18:00", html: nil, mentions: .empty)
        #expect(plain == .init(body: "Azi la 18:00", mentions: .init()))
        
        let html = PlannedMessage.Content(text: "__Azi__", html: "<u>Azi</u>", mentions: .empty)
        #expect(html.formattedBody == "<u>Azi</u>")
        
        let emote = PlannedMessage.Content(text: "/me salută", html: nil, mentions: .empty)
        #expect(emote == .init(type: "m.emote", body: "salută", mentions: .init()))
        #expect(emote.text == "/me salută")
    }
    
    // MARK: - Times
    
    @Test("The time to start with is eight in the morning, or as late as the server allows", arguments: [
        ("2026-12-24T21:40:20Z", "2026-12-25T08:00:00Z"), // The evening before.
        ("2026-12-24T06:10:00Z", "2026-12-24T08:00:00Z"), // The same morning.
        ("2026-12-24T07:59:50Z", "2026-12-25T07:59:00Z") // Eight o'clock tomorrow is more than 24 hours away.
    ])
    func suggestedDate(now: String, expected: String) throws {
        let now = try Date(now, strategy: .iso8601)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        
        let range = ClosedRange<Date>.plannable(longestDelay: 86400, from: now)
        #expect(try range.suggestedDate(calendar: calendar) == Date(expected, strategy: .iso8601))
        #expect(range.lowerBound > now)
        #expect(range.upperBound.timeIntervalSince(now) <= 86400)
    }
    
    // MARK: - Helpers
    
    private func write(_ text: String) {
        composer.context.plainComposerText = .init(string: text)
    }
    
    /// Waits until the composer is empty again.
    private func waitForCleared(after action: () -> Void) async throws {
        let deferred = deferFulfillment(composer.context.$viewState) { $0.bindings.plainComposerText.string.isEmpty }
        action()
        try await deferred.fulfill()
    }
    
    /// Waits until the screen isn't covered any more.
    private func waitForAnswer(to action: () -> Void) async throws {
        try await waitForConfirmation(timeout: .seconds(5)) { confirm in
            userIndicatorController.retractIndicatorWithIdClosure = { _ in confirm() }
            action()
        }
    }
}
