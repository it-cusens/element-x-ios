//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import HTMLParser
import SwiftUI
import WysiwygComposer

/// A space that's the only thing in a bold text, a line or a point of a list.
///
/// The editor with formatting takes it for its own sign for "nothing here yet": it doesn't show the space, and from then on its cursor is one letter off.
/// Bold and then a space is enough for that.
enum LoneSpaces {
    /// The message with its lone spaces where the editor can show them, or `nil` if it has none.
    static func placed(in html: String) -> String? {
        guard html.contains(String.nbsp) else { return nil }
        
        // Nobody sees whether a space is bold, so it goes out of the format.
        var placed = html
        while let range = placed.range(of: format, options: .regularExpression) {
            placed.replaceSubrange(range, with: placed[range].filter { $0 == .nbsp })
        }
        // In a line it has to stay, so it becomes one that the editor doesn't know.
        placed = placed.replacingOccurrences(of: line, with: String.lineSpace, options: .regularExpression)
        guard placed != html else { return nil }
        
        return placed
            // One of the breaks for an empty line beside a list gets lost on the way back.
            .replacingOccurrences(of: "(</(ul|ol|blockquote|pre)>)<br />", with: "$1<br /><br />", options: .regularExpression)
            .replacingOccurrences(of: "<br />(?=<(ul|ol|blockquote|pre)[ >])", with: "<br /><br />", options: .regularExpression)
            // Without a paragraph in it, nothing could be written in a quote once it's emptied.
            .replacingOccurrences(of: "<blockquote>\(String.lineSpace)</blockquote>", with: "<blockquote><p>\(String.lineSpace)</p></blockquote>")
            // The editor makes these from normal spaces. If they stayed, a line couldn't end between the words. At the end of code it's the editor's own sign.
            .replacingOccurrences(of: #"\x{A0}(?!</code></pre>)"#, with: " ", options: .regularExpression)
    }
    
    private static let format = #"(?<!<pre>)<(strong|em|u|del|code)>\x{A0}+</\1>"#
    private static let line = #"(?<=^|<br />|<p>|<li>|<blockquote>|</p>|</ul>|</ol>|</blockquote>|</pre>)\x{A0}(?=$|<br />|<p>|</p>|</li>|<ul>|<ol|<blockquote>|</blockquote>|<pre>)"#
}

extension String {
    /// A space that looks like the normal one (a quarter of an em).
    static let lineSpace = "\u{2005}"
}

extension WysiwygComposerViewModel {
    /// Applies a format to the selected text, or to what's written next.
    func applyKeepingSpaces(_ action: ComposerAction) {
        let selection = attributedContent.selection
        let place = messageRange(of: selection)
        let hasSpaces = attributedContent.text.string.contains(where: \.isSpace)
        apply(action)
        // Without selected text a format only waits for the next letter.
        if hasSpaces, selection.length > 0 || !Self.formats.contains(action) {
            placeLoneSpaces(selecting: place)
        }
    }
    
    /// Shows the message's lone spaces, with the cursor or the selection where it belongs. Returns whether there were any.
    @discardableResult
    func placeLoneSpaces(selecting selection: NSRange? = nil) -> Bool {
        // The message is read again for this, and then an "@room" that's only written, or part of an address, would notify everyone.
        guard let html = LoneSpaces.placed(in: content.html), !html.contains(PillUtilities.atRoom) || getMentionsState().hasAtRoomMention else { return false }
        setHtmlContent(html)
        if let selection, let range = try? attributedContent.text.attributedRange(from: selection) {
            select(range: range)
            textView.selectedRange = range
        }
        return true
    }
    
    /// Where a part of the shown text is in the message, which has no signs for points and empty lines.
    fileprivate func messageRange(of range: NSRange) -> NSRange? {
        try? attributedContent.text.htmlRange(from: range)
    }
    
    fileprivate func isLineEmpty(at range: NSRange) -> Bool {
        guard let text = textView.attributedText else { return true }
        let line = text.attributedSubstring(from: (text.string as NSString).lineRange(for: range))
        return line.htmlChars.allSatisfy { $0.isNewline || $0 == .emptyLine }
    }
    
    fileprivate func isBesideSpace(_ range: NSRange) -> Bool {
        let text = attributedContent.text.string as NSString
        return [range.location - 1, range.upperBound].contains { place in
            place >= 0 && place < text.length && text.substring(with: NSRange(location: place, length: 1)).contains(where: \.isSpace)
        }
    }
    
    /// The formats of the letter before a place, or `nil` at the start of a line or a point.
    fileprivate func formats(before place: Int) -> [ComposerAction]? {
        let text = attributedContent.text
        guard place > 0, place <= text.length else { return nil }
        let letter = (text.string as NSString).substring(with: NSRange(location: place - 1, length: 1))
        guard !letter.contains(where: { $0.isNewline || $0 == "\t" || $0 == .emptyLine }) else { return nil }
        
        let attributes = text.attributes(at: place - 1, effectiveRange: nil)
        let font = (attributes[.font] as? UIFont)?.fontDescriptor.symbolicTraits ?? []
        return Self.formats.filter { format in
            switch format {
            case .bold: font.contains(.traitBold)
            case .italic: font.contains(.traitItalic)
            case .underline: attributes[.underlineStyle] != nil
            case .strikeThrough: attributes[.strikethroughStyle] != nil
            default: attributes[.backgroundColor] != nil
            }
        }
    }
    
    /// The formats that the buttons of the bar show as on.
    fileprivate var formatsInUse: [ComposerAction] {
        Self.formats.filter { actionStates[$0] == .reversed }
    }
    
    /// Switches on, for what's written next, what was on before, and nothing else. Returns whether that changed anything.
    @discardableResult
    fileprivate func resume(_ formats: [ComposerAction]) -> Bool {
        var hasChanged = false
        for format in Self.formats where actionStates[format] != .disabled && formats.contains(format) != formatsInUse.contains(format) {
            apply(format)
            hasChanged = true
        }
        return hasChanged
    }
    
    /// Formats that wait at this place for the next letter don't any more. Going to another place and back does that.
    fileprivate func stopWaiting(at range: NSRange) {
        let end = textView.attributedText.length
        select(range: NSRange(location: messageRange(of: range)?.location == 0 ? end : 0, length: 0))
        select(range: range)
        if messageRange(of: NSRange(location: 0, length: end))?.length == 0 {
            resume([]) // An empty message has no other place.
        }
    }
    
    private static let formats: [ComposerAction] = [.bold, .italic, .underline, .strikeThrough, .inlineCode]
}

/// The editor with formatting, as its text view sees it.
final class SpaceKeepingEditor: WysiwygComposerViewModelProtocol {
    private let editor: WysiwygComposerViewModel
    
    var textView: WysiwygTextView {
        get { editor.textView }
        set { editor.textView = newValue }
    }
    
    var isContentEmpty: Bool {
        editor.isContentEmpty
    }
    
    init(_ editor: WysiwygComposerViewModel) {
        self.editor = editor
    }
    
    func replaceText(range: NSRange, replacementText: String) -> Bool {
        if replacementText == " ", range.length == 0 {
            return writeSpace(at: range)
        }
        
        let cursor = editor.attributedContent.selection
        let place = editor.messageRange(of: range)
        let mayLeaveSpace = replacementText.contains(where: \.isSpace)
            || editor.isBesideSpace(range) && (range.length > 0 || replacementText.allSatisfy(\.isNewline))
        var formats = editor.formatsInUse
        if replacementText.isEmpty {
            if let place, place.length > 0 {
                editor.select(range: range)
                formats = editor.formatsInUse
            } else {
                // With a format that waits for the next letter here, the editor's library would fail, and all formatting would be lost.
                editor.stopWaiting(at: range)
            }
        }
        
        let isLeftToTextView = editor.replaceText(range: range, replacementText: replacementText)
        
        if mayLeaveSpace, editor.placeLoneSpaces(selecting: place.map { NSRange(location: $0.location + replacementText.utf16.count, length: 0) }) {
            editor.resume(formats)
            return false
        }
        // Bold stays on if its first letter is deleted again, or if the keyboard corrects the word before, which it does when a space follows.
        if range.length > 0 || replacementText.isEmpty, cursor == NSRange(location: range.upperBound, length: 0), editor.resume(formats) {
            showMessage()
            return false
        }
        return isLeftToTextView
    }
    
    /// Writes a space so that it isn't a lone one.
    private func writeSpace(at range: NSRange) -> Bool {
        guard editor.actionStates[.codeBlock] != .reversed else {
            // In code a space has to stay what it is. In a new line the editor would hide it when it shows the message anew, so that has to happen before.
            editor.didUpdateText()
            return editor.replaceText(range: range, replacementText: " ")
        }
        
        if editor.isLineEmpty(at: range) {
            _ = editor.replaceText(range: range, replacementText: .lineSpace)
            showMessage()
            return false
        }
        
        let place = editor.messageRange(of: range)
        let formats = editor.formatsInUse
        let formatsBefore = editor.formats(before: range.location)
        // Nobody sees whether a space is bold, so it only gets the formats of the letter before. The others go on waiting for the next letter.
        let formatsOfSpace = formats.filter { formatsBefore?.contains($0) == true }
        editor.resume(formatsOfSpace)
        let isLeftToTextView = editor.replaceText(range: range, replacementText: " ")
        // At the start of a line the editor sometimes has a format on that its buttons don't show.
        let isPlaced = (formatsBefore == nil || formatsOfSpace != formats)
            && editor.placeLoneSpaces(selecting: place.map { NSRange(location: $0.location + 1, length: 0) })
        if editor.resume(formats) || isPlaced {
            showMessage()
            return false
        }
        return isLeftToTextView
    }
    
    /// Shows a change instead of leaving it to the text view, which would write another space.
    /// After a change by the text view, the editor also forgets that a format waits, and the next letter wouldn't look bold.
    private func showMessage() {
        editor.applyAtributedContent()
        editor.updateCompressedHeightIfNeeded()
    }
    
    func select(range: NSRange) {
        editor.select(range: range)
    }
    
    func didUpdateText() {
        editor.didUpdateText()
    }
    
    func enter() {
        editor.enter()
    }
    
    func updateCompressedHeightIfNeeded() {
        editor.updateCompressedHeightIfNeeded()
    }
    
    func getIdealSize(_ proposal: ProposedViewSize) -> CGSize {
        editor.getIdealSize(proposal)
    }
}

private extension Character {
    /// What the editor puts in an empty line.
    static let emptyLine: Character = "\u{200B}"
    
    var isSpace: Bool {
        self == " " || self == "\u{A0}"
    }
}
