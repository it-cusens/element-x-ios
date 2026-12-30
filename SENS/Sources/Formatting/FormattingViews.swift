//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

extension ComposerToolbar {
    var formattingOffer: FormattingOffer {
        var offer = FormattingOffer(takesKeyboard: context.viewState.formatting.isLeaving)
        if !context.viewState.showsFormattingBar, !context.viewState.sendButtonDisabled {
            offer.open = { format in
                context.send(viewAction: format.map { .formatSelection($0) } ?? .enableTextFormatting)
            }
        }
        return offer
    }
}

extension View {
    /// A quiet button at the end of the message box as soon as something is written.
    func offersFormatting(_ offer: FormattingOffer) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            self
            
            if let open = offer.open {
                FormattingButton { open(nil) }
            }
        }
    }
}

private struct FormattingButton: View {
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            CompoundIcon(\.textFormatting, size: .small, relativeTo: .compound.bodyLG)
                .foregroundStyle(.compound.iconSecondary)
                .frame(minHeight: ComposerConstant.minHeight)
                // Easy to hit, without making the box larger.
                .padding(Self.space)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(-Self.space)
        .accessibilityLabel(L10n.screenRoomAttachmentTextFormatting)
    }
    
    private static let space: CGFloat = 12
}

extension UITextView {
    /// Takes the keyboard as soon as the text view is on the screen.
    func takeKeyboard() {
        DispatchQueue.main.async { self.becomeFirstResponder() }
    }
}

extension UIMenu {
    /// The menu for selected words, with our formats first.
    static func offeringFormatting(beside actions: [UIMenuElement], open: @escaping (FormatType) -> Void) -> UIMenu {
        let formats: [FormatType] = [.bold, .italic, .underline, .strikeThrough, .link, .unorderedList, .orderedList]
        let formatMenu = UIMenu(title: FormattingTexts["format"],
                                children: formats.compactMap { format in
                                    format.shortName.map { name in UIAction(title: name) { _ in open(format) } }
                                })
        return UIMenu(children: [formatMenu] + actions)
    }
}

private extension FormatType {
    var shortName: String? {
        switch self {
        case .bold: FormattingTexts["bold"]
        case .italic: FormattingTexts["italic"]
        case .underline: FormattingTexts["underline"]
        case .strikeThrough: FormattingTexts["strikethrough"]
        case .link: FormattingTexts["link"]
        case .unorderedList: FormattingTexts["bulleted_list"]
        case .orderedList: FormattingTexts["numbered_list"]
        case .indent, .unindent, .inlineCode, .codeBlock, .quote: nil
        }
    }
}

/// Our own texts, from `Formatting.xcstrings`.
enum FormattingTexts {
    static subscript(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: nil, table: "Formatting")
    }
}

// MARK: - Previews

struct FormattingViews_Previews: PreviewProvider {
    static let text = "Bună dimineața! Ne vedem joi la 18:00, la sediu."
    
    static var previews: some View {
        VStack(spacing: 24) {
            ComposerToolbar(context: composer().context)
            ComposerToolbar(context: composer(text).context)
            ComposerToolbar(context: formattedComposer(isBarClosed: false).context)
            ComposerToolbar(context: formattedComposer(isBarClosed: true).context)
        }
        .environment(\.timelineContext, TimelineViewModel.mock.context)
        .previewDisplayName("Empty, plain, with the bar, with a closed bar")
    }
    
    static func composer(_ text: String = "") -> ComposerToolbarViewModel {
        .mock(focused: !text.isEmpty, message: text)
    }
    
    static func formattedComposer(isBarClosed: Bool) -> ComposerToolbarViewModel {
        let composer = composer(text)
        composer.context.send(viewAction: .composerAppeared)
        composer.context.send(viewAction: .enableTextFormatting)
        composer.state.wysiwygViewModel.setHtmlContent("Bună dimineața! Ne vedem <strong>joi la 18:00</strong>, la sediu.")
        composer.state.formatting = .init(isBarClosed: isBarClosed)
        return composer
    }
}
