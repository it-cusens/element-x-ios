//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
@testable import ElementX
import SwiftUI
import Testing
import WysiwygComposer

/// The real message box in a window, because a text got lost, and the keyboard went away, while the box changed from one editor to the other.
struct FormattingBoxTests {
    @Test("A text that's already written stays when formatting is switched on and off, and so does the keyboard",
          arguments: ["Ne vedem joi la sediu", "Salut,\n\nNe vedem joi\nla sediu", "Trimite la <cineva>", "# Program\n1. Joi", "Unu\n---\nDoi",
                      "Vezi https://example.com/a_b\n\nPe curând", "<!-- **joi** -->"])
    func switchOnAndOff(text: String) async throws {
        let box = try ShownMessageBox()
        try await box.write(text)
        
        box.context.send(viewAction: .enableTextFormatting)
        #expect(await box.waitUntil { box.formattedText.hasSameWords(as: text) && box.isWriting })
        // Nothing that comes later empties the box again.
        try await Task.sleep(for: .milliseconds(700))
        #expect(box.shownText?.hasSameWords(as: text) == true, "The box shows: \(box.shownText ?? "")")
        #expect(box.isWriting, "The keyboard went away.")
        #expect(box.context.formatItems.contains { $0.type == .bold && $0.state == .enabled })
        
        box.context.send(viewAction: .closeTextFormatting)
        #expect(await box.waitUntil { box.context.viewState.showsFormattingBar == false && box.shownText?.hasSameWords(as: text) == true },
                "The box shows: \(box.shownText ?? "")")
        #expect(await box.waitUntil { box.isWriting }, "The keyboard went away.")
    }
    
    @Test("A text without formatting comes back as it was, with its spaces, empty lines and mentions")
    func closeWithoutFormatting() async throws {
        let box = try ShownMessageBox()
        try await box.write("Salut,\n\n\nNe vedem  joi cu ")
        box.mention("@ana:example.com", name: "Ana")
        try #require(await box.waitUntil { box.mentions == ["@ana:example.com"] })
        let text = box.context.plainComposerText.string
        
        box.context.send(viewAction: .enableTextFormatting)
        #expect(await box.waitUntil { box.wysiwygViewModel.getMentionsState().userIds == ["@ana:example.com"] })
        #expect(box.context.plainComposerText.string.isEmpty)
        
        box.context.send(viewAction: .closeTextFormatting)
        #expect(await box.waitUntil { box.shownText == text })
        #expect(box.context.composerFormattingEnabled == false)
        #expect(box.mentions == ["@ana:example.com"])
    }
    
    @Test("Selected words have our formats in their menu, get the one that's picked, and stay selected")
    func formatSelection() async throws {
        let box = try ShownMessageBox()
        try await box.write("Ne vedem joi la sediu")
        let range = try await box.select("joi")
        
        let textView = try #require(box.textView)
        let menu = textView.delegate?.textView?(textView, editMenuForTextIn: range, suggestedActions: [UIAction(title: "Copy") { _ in }])
        #expect(menu?.children.map(\.title) == [FormattingTexts["format"], "Copy"])
        #expect((menu?.children.first as? UIMenu)?.children.first?.title == FormattingTexts["bold"])
        
        box.context.send(viewAction: .formatSelection(.bold))
        #expect(await box.waitUntil { box.wysiwygViewModel.content.html == "Ne vedem <strong>joi</strong> la sediu" }, "\(box.wysiwygViewModel.content.html)")
        #expect(await box.waitUntil { box.selectedText == "joi" })
        #expect(box.context.viewState.showsFormattingBar == true)
    }
    
    @Test("With formatting in it, closing the bar changes nothing in the message, and after sending the plain box is back")
    func closeWithFormatting() async throws {
        let box = try ShownMessageBox()
        var sent: [String?] = []
        let sending = box.viewModel.actions.sink { action in
            if case .sendMessage(_, let html, _, _) = action { sent.append(html) }
        }
        try await box.write("Ne vedem **joi**")
        box.context.send(viewAction: .enableTextFormatting)
        #expect(await box.waitUntil { box.shownText == "Ne vedem joi" })
        
        box.context.send(viewAction: .closeTextFormatting)
        #expect(await box.waitUntil { box.context.viewState.showsFormattingBar == false && box.isWriting })
        #expect(box.shownText == "Ne vedem joi")
        
        box.context.send(viewAction: .sendMessage)
        #expect(sent == ["Ne vedem <strong>joi</strong>"])
        box.viewModel.process(timelineAction: .clear)
        #expect(await box.waitUntil { box.shownText?.isEmpty == true && box.isWriting })
        #expect(box.context.composerFormattingEnabled == false)
        sending.cancel()
    }
    
    @Test("Everyone in the room is only notified if they're mentioned, not for an address with the same letters",
          arguments: [("Scrie la contact@roomservice.ro", false), ("Salut @room", true)])
    func roomMention(text: String, mentionsRoom: Bool) async throws {
        let box = try ShownMessageBox()
        var sent: [Bool] = []
        let sending = box.viewModel.actions.sink { action in
            if case .sendMessage(_, _, _, let mentions) = action { sent.append(mentions.atRoom) }
        }
        try await box.write(text)
        box.context.send(viewAction: .enableTextFormatting)
        #expect(await box.waitUntil { !box.formattedText.isEmpty })
        
        box.context.send(viewAction: .sendMessage)
        #expect(sent == [mentionsRoom])
        sending.cancel()
    }
    
    @Test("A photo gets the text as its description, with its formatting")
    func caption() async throws {
        let box = try ShownMessageBox()
        try await box.write("Poze de **joi**")
        box.context.send(viewAction: .enableTextFormatting)
        #expect(await box.waitUntil { box.shownText == "Poze de joi" })
        
        box.context.send(viewAction: .closeTextFormatting)
        box.context.send(viewAction: .attach(.photoLibrary))
        #expect(box.context.plainComposerText.string == "Poze de __joi__")
    }
    
    @Test("While formatting is on, an older message without formatting is edited as it was sent, and cancelling leads back to the plain box")
    func editPlainMessage() async throws {
        let box = try ShownMessageBox()
        try await box.write("Ne vedem **joi**")
        box.context.send(viewAction: .enableTextFormatting)
        #expect(await box.waitUntil { box.shownText == "Ne vedem joi" })
        box.context.send(viewAction: .closeTextFormatting)
        
        box.viewModel.process(timelineAction: .setMode(mode: .edit(originalEventOrTransactionID: .eventID("message"), type: .default)))
        box.viewModel.process(timelineAction: .setText(plainText: "Vineri\nla sediu <3", htmlText: nil))
        #expect(await box.waitUntil { box.shownText == "Vineri\nla sediu <3" }, "The box shows: \(box.shownText ?? "")")
        
        box.context.send(viewAction: .cancelEdit)
        #expect(await box.waitUntil { box.shownText?.isEmpty == true && box.isWriting })
        #expect(box.context.composerFormattingEnabled == false)
    }
    
    @Test("A saved draft brings its own text, whatever is in the box")
    func drafts() async throws {
        let drafts = ComposerDraftServiceMock(.init())
        let box = try ShownMessageBox(drafts: drafts)
        try await box.write("Altceva")
        
        drafts.loadDraftReturnValue = .success(.init(plainText: "__Joi__ la 18", htmlText: "<strong>Joi</strong> la 18", draftType: .newMessage))
        await box.viewModel.loadDraft()
        #expect(await box.waitUntil { box.shownText == "Joi la 18" })
        #expect(box.wysiwygViewModel.content.html == "<strong>Joi</strong> la 18")
        #expect(box.context.plainComposerText.string.isEmpty)
        
        drafts.loadDraftReturnValue = .success(.init(plainText: "Vineri", htmlText: nil, draftType: .newMessage))
        await box.viewModel.loadDraft()
        #expect(await box.waitUntil { box.shownText == "Vineri" })
        #expect(box.context.composerFormattingEnabled == false)
    }
}

/// A message box on the screen of the simulator.
final class ShownMessageBox {
    let wysiwygViewModel = WysiwygComposerViewModel(parserStyle: .elementX)
    let viewModel: ComposerToolbarViewModel
    
    private let window: UIWindow
    
    var context: ComposerToolbarViewModel.Context {
        viewModel.context
    }
    
    /// The editor that's on the screen, with or without formatting.
    var textView: UITextView? {
        window.shownTextView
    }
    
    /// What one reads in the box.
    var shownText: String? {
        textView?.text
    }
    
    var selectedText: String? {
        textView.map { ($0.text as NSString).substring(with: $0.selectedRange) }
    }
    
    /// The members that the plain text mentions.
    var mentions: [String] {
        let text = context.plainComposerText
        var mentions: [String] = []
        text.enumerateAttribute(.MatrixUserID, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let userID = value as? String { mentions.append(userID) }
        }
        return mentions
    }
    
    /// What the editor with formatting would send.
    var formattedText: String {
        wysiwygViewModel.content.markdown
    }
    
    /// Whether the keyboard writes into this box.
    var isWriting: Bool {
        textView?.isFirstResponder == true
    }
    
    init(drafts: ComposerDraftServiceMock = .init(.init())) throws {
        viewModel = ComposerToolbarViewModel(roomProxy: JoinedRoomProxyMock(.init()),
                                             wysiwygViewModel: wysiwygViewModel,
                                             completionSuggestionService: CompletionSuggestionServiceMock(configuration: .init()),
                                             mediaProvider: MediaProviderMock(.init()),
                                             mentionDisplayHelper: ComposerMentionDisplayHelper.mock,
                                             userSettings: .mock(),
                                             analyticsService: AnalyticsServiceMock(.init()),
                                             composerDraftService: drafts)
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: ComposerToolbar(context: viewModel.context).frame(maxHeight: .infinity, alignment: .bottom))
        window.makeKeyAndVisible()
    }
    
    isolated deinit {
        window.isHidden = true
    }
    
    /// Writes into the box as the keyboard does.
    func write(_ text: String) async throws {
        context.composerFocused = true
        try #require(await waitUntil { isWriting }, "The box can't be written in.")
        textView?.insertText(text)
        try #require(await waitUntil { context.plainComposerText.string == text })
    }
    
    /// Selects words as a finger does.
    func select(_ words: String) async throws -> NSRange {
        let textView = try #require(textView)
        let range = (textView.text as NSString).range(of: words)
        textView.selectedRange = range
        try #require(await waitUntil { context.selectedRange == range })
        return range
    }
    
    /// Picks a member from the suggestions, at the end of the text.
    func mention(_ userID: String, name: String) {
        let text = NSMutableAttributedString(attributedString: context.plainComposerText)
        text.append(.init(string: "@a"))
        context.plainComposerText = text
        let range = NSRange(location: text.length - 2, length: 2)
        context.send(viewAction: .selectedSuggestion(.init(suggestionType: .user(.init(id: userID, displayName: name, avatarURL: nil)),
                                                           range: range,
                                                           rawSuggestionText: "a")))
    }
    
    func waitUntil(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<100 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }
}

private extension UIView {
    var shownTextView: UITextView? {
        self as? UITextView ?? subviews.lazy.compactMap(\.shownTextView).first
    }
}

private extension String {
    /// Whether both have the same letters and digits in the same order, whatever stands for spaces and formatting.
    func hasSameWords(as other: String) -> Bool {
        filter { $0.isLetter || $0.isNumber } == other.filter { $0.isLetter || $0.isNumber }
    }
}
