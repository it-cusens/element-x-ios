//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// What a search needs to know about a message.
nonisolated struct RoomMessage: Identifiable, Equatable {
    enum Kind { case text, file, image, video, audio, gallery, poll }
    
    /// The ID of the event.
    let id: String
    let sender: TimelineItemSender
    let isOwn: Bool
    let date: Date
    /// The message that started the thread, if this is a reply in one.
    let threadRootEventID: String?
    let kind: Kind
    /// Everything that can be found, such as the name of a file and what was written about it.
    let text: String
    let words: MessageWords
    
    init(id: String, sender: TimelineItemSender, isOwn: Bool = false, date: Date, threadRootEventID: String? = nil, kind: Kind = .text, text: String) {
        self.id = id
        self.sender = sender
        self.isOwn = isOwn
        self.date = date
        self.threadRootEventID = threadRootEventID
        self.kind = kind
        self.text = text
        words = MessageWords(text)
    }
}

nonisolated extension RoomMessage {
    /// There's none for what has no words, such as a voice message or a deleted one, and for messages that aren't sent yet.
    init?(_ event: EventTimelineItemProxy) {
        guard let id = event.id.eventID, case .msgLike(let content) = event.content, let (kind, texts) = content.kind.searchableTexts else { return nil }
        let text = texts.filter { !$0.isEmpty }.joined(separator: " · ")
        guard !text.isEmpty else { return nil }
        self.init(id: id, sender: event.sender, isOwn: event.isOwn, date: event.timestamp, threadRootEventID: content.threadRoot, kind: kind, text: text)
    }
}

private nonisolated extension MsgLikeKind {
    var searchableTexts: (RoomMessage.Kind, [String])? {
        switch self {
        case .message(let content):
            return content.msgType.searchableTexts
        case .poll(let question, _, _, let answers, _, _, _):
            let answers = answers.map { (id: $0.id, text: $0.text) }
            // The request to confirm an announcement only repeats its beginning.
            guard !ReadConfirmation.isRequest(question: question, answers: answers) else { return nil }
            // An event is a poll as well, but its answers are the same in all of them.
            return EventCard.isEvent(answers: answers) ? (.text, [question]) : (.poll, [question] + answers.map(\.text))
        default:
            return nil
        }
    }
}

private nonisolated extension MessageType {
    var searchableTexts: (RoomMessage.Kind, [String])? {
        switch self {
        case .text(let content): (.text, [content.formatted == nil ? content.body.withoutGIFAddress : content.body.withoutGIFAddress.withoutMarkdown])
        case .notice(let content): (.text, [content.formatted == nil ? content.body : content.body.withoutMarkdown])
        case .emote(let content): (.text, [content.formatted == nil ? content.body : content.body.withoutMarkdown])
        case .file(let content): (.file, [content.filename, content.caption ?? ""])
        case .audio(let content): content.voice == nil ? (.audio, [content.filename, content.caption ?? ""]) : nil
        // The name of a picture is mostly just a number.
        case .image(let content): (.image, [content.caption ?? content.filename])
        case .video(let content): (.video, [content.caption ?? content.filename])
        case .gallery(let content): (.gallery, [content.body] + content.itemtypes.compactMap(\.fileName))
        case .location, .other: nil
        }
    }
}

private nonisolated extension GalleryItemType {
    var fileName: String? {
        switch self {
        case .file(let content): content.filename
        case .audio(let content): content.filename
        case .image, .video, .other: nil
        }
    }
}
