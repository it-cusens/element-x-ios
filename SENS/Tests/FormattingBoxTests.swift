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
    
    @Test("Bold and then a space: the space shows, and the next letters come behind it and are bold",
          arguments: [FormatType.bold, .italic, .underline, .strikeThrough, .inlineCode])
    func spaceAfterFormat(_ format: FormatType) async throws {
        let box = try await ShownMessageBox(formatting: "Ne vedem")
        box.context.send(viewAction: .composerAction(action: format.composerAction))
        
        box.type(" ")
        #expect(await box.waitUntil { box.isShown("Ne vedem |") }, "The box shows: \(box.shownTextWithCursor)")
        #expect(box.context.formatItems.contains { $0.type == format && $0.state == .reversed }, "The button went off.")
        
        for (letter, shown) in [("j", "Ne vedem j|"), ("o", "Ne vedem jo|"), (" ", "Ne vedem jo |"), ("i", "Ne vedem jo i|")] {
            box.type(letter)
            #expect(await box.waitUntil { box.isShown(shown) }, "The box shows: \(box.shownTextWithCursor)")
        }
        let tags: [FormatType: String] = [.bold: "strong", .italic: "em", .underline: "u", .strikeThrough: "del", .inlineCode: "code"]
        let tag = try #require(tags[format])
        #expect(box.wysiwygViewModel.content.html == "Ne vedem <\(tag)>jo i</\(tag)>")
    }
    
    @Test("A space at the start of a line or a point shows too, and the letters come behind it")
    func spaceAtStart() async throws {
        let box = try await ShownMessageBox(formatting: "Salut")
        for (key, shown) in [("\n", "Salut\n|"), (" ", "Salut\n |"), ("a", "Salut\n a|"), ("b", "Salut\n ab|")] {
            box.type(key)
            #expect(await box.waitUntil { box.isShown(shown) }, "The box shows: \(box.shownTextWithCursor)")
        }
        
        let list = try await ShownMessageBox(formatting: "a")
        list.delete()
        list.context.send(viewAction: .composerAction(action: .unorderedList))
        for (key, shown) in [(" ", "\t•\t |"), ("a", "\t•\t a|"), ("b", "\t•\t ab|")] {
            list.type(key)
            #expect(await list.waitUntil { list.isShown(shown) }, "The box shows: \(list.shownTextWithCursor)")
        }
        #expect(list.wysiwygViewModel.content.html.withNormalSpaces == "<ul><li> ab</li></ul>")
        
        let empty = try await ShownMessageBox(formatting: "a")
        empty.delete()
        empty.context.send(viewAction: .composerAction(action: .bold))
        for (key, shown) in [(" ", " |"), ("a", " a|"), ("b", " ab|")] {
            empty.type(key)
            #expect(await empty.waitUntil { empty.isShown(shown) }, "The box shows: \(empty.shownTextWithCursor)")
        }
    }
    
    @Test("If only the space of a bold text loses its words or its format, it stays, and so does the selection")
    func spaceThatIsLeft() async throws {
        let box = try await ShownMessageBox(formatting: "**Ne vedem** joi")
        try await box.selectFormatted("Ne")
        box.context.send(viewAction: .composerAction(action: .bold))
        #expect(await box.waitUntil { box.selectedText == "Ne" })
        try await box.selectFormatted("vedem")
        box.context.send(viewAction: .composerAction(action: .bold))
        
        #expect(await box.waitUntil { box.shownText?.withNormalSpaces == "Ne vedem joi" && box.selectedText == "vedem" }, "The box shows: \(box.shownTextWithCursor)")
        #expect(box.wysiwygViewModel.content.html == "Ne vedem joi")
        
        let word = try await ShownMessageBox(formatting: "**Salut**")
        word.type(" ")
        try await word.selectFormatted("Salut")
        word.context.send(viewAction: .composerAction(action: .bold))
        #expect(await word.waitUntil { word.shownText?.withNormalSpaces == "Salut " && word.selectedText == "Salut" }, "The box shows: \(word.shownTextWithCursor)")
        #expect(word.wysiwygViewModel.content.html.withNormalSpaces == "Salut ")
    }
    
    @Test("Bold stays on if its first letter is deleted again, and if the keyboard corrects the word before")
    func formatStaysOn() async throws {
        let box = try await ShownMessageBox(formatting: "Ne vdem")
        box.context.send(viewAction: .composerAction(action: .bold))
        try box.correct("vdem", with: "vedem")
        #expect(await box.waitUntil { box.isShown("Ne vedem|") }, "The box shows: \(box.shownTextWithCursor)")
        for key in [" ", "k"] {
            box.type(key)
            try await Task.sleep(for: .milliseconds(50))
        }
        box.delete()
        #expect(await box.waitUntil { box.isShown("Ne vedem |") }, "The box shows: \(box.shownTextWithCursor)")
        box.type("j")
        #expect(await box.waitUntil { box.wysiwygViewModel.content.html == "Ne vedem <strong>j</strong>" }, "\(box.wysiwygViewModel.content.html)")
        #expect(box.isShown("Ne vedem j|"), "The box shows: \(box.shownTextWithCursor)")
    }
    
    @Test("Code gets no space of its own and keeps those at the start of a line, and a quote can be written in again after its space is deleted",
          arguments: [(ComposerAction.codeBlock, ["a", "\n", " ", " ", "b"], "<pre><code>a\n  b</code></pre>"), (.quote, [" ", "", "a", "b"], "<blockquote>ab</blockquote>")])
    func blocks(_ action: ComposerAction, keys: [String], html: String) async throws {
        let box = try await ShownMessageBox(formatting: "a")
        box.delete()
        box.context.send(viewAction: .composerAction(action: action))
        for key in keys {
            key.isEmpty ? box.delete() : box.type(key)
            try await Task.sleep(for: .milliseconds(150))
        }
        #expect(box.wysiwygViewModel.content.html == html)
        #expect(box.shownTextWithCursor.hasSuffix("b|"), "The box shows: \(box.shownTextWithCursor)")
    }
    
    @Test("Deleting an empty line while Bold waits there leaves the formatting of the lines before")
    func deleteEmptyLine() async throws {
        let box = try await ShownMessageBox(formatting: "**Joi** la 18")
        box.type("\n")
        box.context.send(viewAction: .composerAction(action: .bold))
        for key in ["x", "", ""] {
            key.isEmpty ? box.delete() : box.type(key)
            try await Task.sleep(for: .milliseconds(150))
        }
        #expect(box.wysiwygViewModel.content.html == "<strong>Joi</strong> la 18")
        #expect(box.isShown("Joi la 18|"), "The box shows: \(box.shownTextWithCursor)")
    }
    
    @Test("An \"@room\" that's only written stays a text, and the cursor stays where it is")
    func writtenRoomMention() async throws {
        let box = try await ShownMessageBox(formatting: "Salut")
        for key in [" ", "@", "r", "o", "o", "m"] {
            box.type(key)
            try await Task.sleep(for: .milliseconds(50))
        }
        let isMention = box.wysiwygViewModel.getMentionsState().hasAtRoomMention
        box.context.send(viewAction: .composerAction(action: .bold))
        for (key, shown) in [(" ", "Salut @room |"), ("j", "Salut @room j|")] {
            box.type(key)
            #expect(await box.waitUntil { box.isShown(shown) }, "The box shows: \(box.shownTextWithCursor)")
        }
        #expect(box.wysiwygViewModel.getMentionsState().hasAtRoomMention == isMention)
        #expect(box.wysiwygViewModel.content.html == "Salut @room <strong>j</strong>")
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
    
    /// A box with the bar open, and the cursor behind the text.
    convenience init(formatting text: String) async throws {
        try self.init()
        try await write(text)
        try #require(await waitUntil { context.selectedRange.location == text.utf16.count })
        context.send(viewAction: .enableTextFormatting)
        try #require(await waitUntil { formattedText.hasSameWords(as: text) && isWriting })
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
    
    /// Writes in the editor with formatting. The keyboard asks before each change, `insertText` alone doesn't.
    func type(_ text: String) {
        guard let textView else { return }
        if textView.delegate?.textView?(textView, shouldChangeTextIn: textView.selectedRange, replacementText: text) == true {
            textView.insertText(text)
        }
    }
    
    /// Deletes there what's selected, or the letter before the cursor.
    func delete() {
        guard let textView else { return }
        let selection = textView.selectedRange
        let range = selection.length > 0 ? selection : NSRange(location: max(selection.location - 1, 0), length: min(selection.location, 1))
        if textView.delegate?.textView?(textView, shouldChangeTextIn: range, replacementText: "") == true {
            textView.deleteBackward()
        }
    }
    
    /// Selects words there.
    func selectFormatted(_ words: String) async throws {
        let textView = try #require(textView)
        let range = (textView.text as NSString).range(of: words)
        textView.selectedRange = range
        try #require(await waitUntil { wysiwygViewModel.attributedContent.selection == range })
    }
    
    /// Replaces a word as the keyboard does when it corrects one.
    func correct(_ word: String, with correction: String) throws {
        let textView = try #require(textView)
        let range = (textView.text as NSString).range(of: word)
        if textView.delegate?.textView?(textView, shouldChangeTextIn: range, replacementText: correction) == true {
            textView.textStorage.replaceCharacters(in: range, with: correction)
            textView.selectedRange = NSRange(location: range.location + correction.utf16.count, length: 0)
            textView.delegate?.textViewDidChange?(textView)
        }
    }
    
    /// Whether the box shows this text with the cursor at the "|", and the message is the same, with each letter as bold as it's sent.
    /// What kind of space it is doesn't matter.
    func isShown(_ text: String) -> Bool {
        // The editor has a new line behind code at the end.
        let text = wysiwygViewModel.content.html.hasSuffix("</code>") ? text + "\n" : text
        let message = wysiwygViewModel.attributedContent.text
        return shownTextWithCursor == text && message.string.withNormalSpaces == text.filter { $0 != "|" } && textView?.attributedText.looksOfLetters == message.looksOfLetters
    }
    
    var shownTextWithCursor: String {
        guard let textView else { return "" }
        let place = textView.selectedRange.location
        let text = textView.text as NSString
        return (text.substring(to: place) + "|" + text.substring(from: place)).withNormalSpaces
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

private extension NSAttributedString {
    /// How each letter looks, without the spaces.
    var looksOfLetters: [String] {
        (0..<length).compactMap { place in
            let letter = (string as NSString).substring(with: NSRange(location: place, length: 1))
            guard letter.contains(where: \.isLetter) else { return nil }
            let attributes = attributes(at: place, effectiveRange: nil)
            let traits = (attributes[.font] as? UIFont)?.fontDescriptor.symbolicTraits ?? []
            let look = [traits.contains(.traitBold) ? "bold" : nil, traits.contains(.traitItalic) ? "italic" : nil, attributes[.underlineStyle] == nil ? nil : "underline",
                        attributes[.strikethroughStyle] == nil ? nil : "strikethrough", attributes[.backgroundColor] == nil ? nil : "code"]
            return ([letter] + look.compactMap { $0 }).joined(separator: " ")
        }
    }
}

private extension String {
    var withNormalSpaces: String {
        replacingOccurrences(of: "[\\x{A0}\\x{2005}]", with: " ", options: .regularExpression).replacingOccurrences(of: "\u{200B}", with: "")
    }
    
    /// Whether both have the same letters and digits in the same order, whatever stands for spaces and formatting.
    func hasSameWords(as other: String) -> Bool {
        filter { $0.isLetter || $0.isNumber } == other.filter { $0.isLetter || $0.isNumber }
    }
}
