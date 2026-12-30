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

/// Sending what's in the composer as an announcement.
final class ConfirmationsComposerTests {
    private let composer: ComposerToolbarViewModel
    private let announcementComposer: AnnouncementComposer
    private let userIndicatorController = UserIndicatorControllerMock()
    private var sentTypes: [String] = []
    /// The message with this number isn't sent.
    private var failingMessage: Int?
    /// Called while the server is working on its answer.
    private var onSend: (() -> Void)?
    private var sentAsAlways: [String] = []
    private var timesShownNewestMessage = 0
    private var cancellables: Set<AnyCancellable> = []
    
    private var text: String {
        composer.context.plainComposerText.string
    }
    
    init() {
        let client = ClientSDKMock(.init())
        let room = RoomSDKMock()
        client.getRoomRoomIdReturnValue = room
        composer = ComposerToolbarViewModel(roomProxy: JoinedRoomProxyMock(.init()),
                                            wysiwygViewModel: WysiwygComposerViewModel(),
                                            completionSuggestionService: CompletionSuggestionServiceMock(configuration: .init()),
                                            mediaProvider: MediaProviderMock(.init()),
                                            mentionDisplayHelper: ComposerMentionDisplayHelper.mock,
                                            userSettings: .mock(),
                                            analyticsService: AnalyticsServiceMock(.init()),
                                            composerDraftService: ComposerDraftServiceMock(.init()))
        var showNewestMessage: () -> Void = { }
        announcementComposer = AnnouncementComposer(ReadConfirmations(client: client), room: JoinedRoomProxyMock(.init(isEncrypted: false)), composer: composer,
                                                    userIndicatorController: userIndicatorController) { showNewestMessage() }
        showNewestMessage = { [weak self] in self?.timesShownNewestMessage += 1 }
        room.sendRawEventTypeContentRequestConfigOverrideClosure = { [weak self] type, _, _ in
            guard let self else { return "" }
            onSend?()
            guard sentTypes.count != failingMessage else { throw ClientError.Generic(msg: "No connection", details: nil) }
            sentTypes.append(type)
            return "$new"
        }
        
        // As in RoomScreenCoordinator.
        composer.actions
            .sink { [weak self] action in
                guard let self, !announcementComposer.takes(action), case .sendMessage(let text, _, _, _) = action else { return }
                sentAsAlways.append(text)
            }
            .store(in: &cancellables)
    }
    
    @Test("The author hears who can see the answers before anything is sent")
    func explain() throws {
        write("Salut")
        announcementComposer.explain()
        let alert = try #require(announcementComposer.alertInfo)
        #expect(alert.id == .explanation)
        #expect(alert.message?.contains(ConfirmationTexts["have_read"]) == true)
        #expect(sentTypes.isEmpty)
        #expect(text == "Salut")
    }
    
    @Test("Only the announcement asks for confirmations, and the next message goes out as always")
    func send() async throws {
        write("Salut")
        try await waitForAnswer { announcementComposer.send() }
        #expect(sentTypes == ["m.room.message", "org.matrix.msc3381.poll.start"])
        #expect(text.isEmpty)
        #expect(timesShownNewestMessage == 1)
        #expect(announcementComposer.alertInfo == nil)
        #expect(sentAsAlways.isEmpty)
        
        write("Bună")
        composer.context.send(viewAction: .sendMessage)
        #expect(sentAsAlways == ["Bună"])
        #expect(sentTypes.count == 2)
    }
    
    @Test("Sending again before the server has answered does nothing")
    func sendTwice() async throws {
        write("Salut")
        onSend = { [composer] in composer.context.send(viewAction: .sendMessage) }
        try await waitForAnswer {
            announcementComposer.send()
            announcementComposer.send()
        }
        #expect(sentTypes.count == 2)
        #expect(sentAsAlways.isEmpty)
    }
    
    @Test("An announcement that didn't go out stays in the composer")
    func sendOffline() async throws {
        failingMessage = 0
        write("Salut")
        try await waitForAnswer { announcementComposer.send() }
        #expect(text == "Salut")
        #expect(announcementComposer.alertInfo?.id == .notSent)
        #expect(timesShownNewestMessage == 0)
    }
    
    @Test("If only the request didn't go out, the author hears how to ask again")
    func sendWithoutRequest() async throws {
        failingMessage = 1
        write("Salut")
        try await waitForAnswer { announcementComposer.send() }
        #expect(sentTypes == ["m.room.message"])
        #expect(text.isEmpty)
        #expect(announcementComposer.alertInfo?.id == .onlyAnnounced)
    }
    
    @Test("Changes to a message can't ask for confirmations")
    func offer() {
        #expect(announcementComposer.isOffered(for: composer.context.viewState))
        composer.process(timelineAction: .setMode(mode: .edit(originalEventOrTransactionID: .eventID("$message"), type: .default)))
        #expect(!announcementComposer.isOffered(for: composer.context.viewState))
    }
    
    // MARK: - Helpers
    
    private func write(_ text: String) {
        composer.context.plainComposerText = .init(string: text)
    }
    
    /// Waits until the composer takes messages again.
    private func waitForAnswer(to action: () -> Void) async throws {
        try await waitForConfirmation(timeout: .seconds(5)) { confirm in
            userIndicatorController.retractIndicatorWithIdClosure = { _ in
                // What happens to the text and the alert comes right after, in the same turn.
                Task { confirm() }
            }
            action()
        }
    }
}
