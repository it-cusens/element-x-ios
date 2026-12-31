//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
import Compound
import SwiftUI

enum SearchInRoomScreenCoordinatorAction {
    case displayMessage(eventID: String, threadRootEventID: String?)
}

final class SearchInRoomScreenCoordinator: CoordinatorProtocol {
    private let search: SearchInRoom
    private let roomName: String
    private let mediaProvider: MediaProviderProtocol
    
    private let actionsSubject = PassthroughSubject<SearchInRoomScreenCoordinatorAction, Never>()
    var actionsPublisher: AnyPublisher<SearchInRoomScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(roomProxy: JoinedRoomProxyProtocol, userSession: UserSessionProtocol) {
        search = SearchInRoom(room: roomProxy)
        let clientProxy = userSession.clientProxy
        roomName = clientProxy.roomSummaryForIdentifier(roomProxy.id)?.nameWithSpace(clientProxy.spaceNames) ?? roomProxy.infoPublisher.value.displayName ?? ""
        mediaProvider = userSession.mediaProvider
    }
    
    func toPresentable() -> AnyView {
        AnyView(SearchInRoomScreen(search: search, roomName: roomName, mediaProvider: mediaProvider) { [actionsSubject] message in
            actionsSubject.send(.displayMessage(eventID: message.id, threadRootEventID: message.threadRootEventID))
        })
    }
}

struct SearchInRoomScreen: View {
    @Bindable var search: SearchInRoom
    let roomName: String
    let mediaProvider: MediaProviderProtocol?
    let openMessage: (RoomMessage) -> Void
    
    @FocusState private var isFieldFocused: Bool
    
    var body: some View {
        VStack(spacing: 0) {
            SearchField(text: $search.query, isFocused: $isFieldFocused)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .titleInGreenHeader()
            
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(.compound.bgCanvasDefault)
        .navigationTitle(SearchInRoomTexts["search_in_room"])
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .greenHeader()
        .onAppear {
            search.screenDidAppear()
            // After a look at one of the messages, the list shows as it was, without the keyboard.
            if search.query.isEmpty { isFieldFocused = true }
        }
        .onDisappear { search.screenDidDisappear() }
    }
    
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            VStack(spacing: 0) {
                Text(SearchInRoomTexts["search_in_room"])
                    .font(.compound.bodyLGSemibold)
                    .foregroundStyle(.compound.textPrimary, inGreenHeader: .white)
                if !roomName.isEmpty {
                    Text(roomName)
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary, inGreenHeader: .white.opacity(0.85))
                }
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }
    
    @ViewBuilder
    private var content: some View {
        if let answer = search.answer {
            if answer.messages.isEmpty, case .complete(let unreadableCount) = answer.progress {
                nothingFound(for: answer.query, unreadableCount: unreadableCount)
            } else {
                list(answer)
            }
        } else {
            Text(SearchInRoomTexts["search_hint"])
                .font(.compound.bodyMD)
                .foregroundStyle(.compound.textSecondary)
                .multilineTextAlignment(.center)
                .padding(40)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }
    
    private func list(_ answer: SearchInRoom.Answer) -> some View {
        ScrollViewReader { proxy in
            List {
                ForEach(answer.messages) { message in
                    FoundMessageCell(message: message, search: answer.search, mediaProvider: mediaProvider) { openMessage(message) }
                }
                
                SearchProgressLabel(progress: answer.progress) { search.tryAgain() }
                    .onAppear { search.scrolledToEnd() }
            }
            .compoundList(.plain)
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: answer.query) {
                guard let newest = answer.messages.first else { return }
                proxy.scrollTo(newest.id, anchor: .top)
            }
        }
    }
    
    private func nothingFound(for query: String, unreadableCount: Int) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                TitleAndIcon(title: SearchInRoomTexts.nothingFound(for: query),
                             subtitle: SearchInRoomTexts["search_nothing_found_message"],
                             icon: \.search,
                             iconStyle: .defaultSolid)
                if unreadableCount > 0 {
                    Text(SearchInRoomTexts.unreadable(unreadableCount))
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(40)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
    }
}

/// A search field in the header. The system's own would move the title away while somebody types.
private struct SearchField: View {
    @Binding var text: String
    let isFocused: FocusState<Bool>.Binding
    
    @Environment(\.modeWithGreenHeader) private var modeWithGreenHeader
    
    var body: some View {
        HStack(spacing: 8) {
            CompoundIcon(\.search, size: .small, relativeTo: .compound.bodyLG)
                .accessibilityHidden(true)
            
            TextField(SearchInRoomTexts["search_in_room"],
                      text: $text,
                      prompt: Text(L10n.actionSearch).foregroundStyle(modeWithGreenHeader == nil ? .compound.textSecondary : Color.white.opacity(0.8)))
                .focused(isFocused)
                .font(.compound.bodyLG)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            
            if !text.isEmpty {
                Button {
                    text = ""
                    isFocused.wrappedValue = true
                } label: {
                    CompoundIcon(\.close, size: .small, relativeTo: .compound.bodyLG)
                        .padding(8)
                        .contentShape(.rect)
                }
                .padding(-8)
                .accessibilityLabel(L10n.actionClear)
            }
        }
        .foregroundStyle(.compound.textPrimary, inGreenHeader: .white)
        .tint(modeWithGreenHeader == nil ? nil : .white)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background {
            if modeWithGreenHeader == nil {
                Capsule().fill(.compound.bgSubtleSecondary)
            } else {
                LighterCapsule(white: Shade.whiteOnHeader)
            }
        }
        .contentShape(.capsule)
        .onTapGesture { isFocused.wrappedValue = true }
    }
}

private struct FoundMessageCell: View {
    let message: RoomMessage
    let search: MessageSearch
    let mediaProvider: MediaProviderProtocol?
    let action: () -> Void
    
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    
    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 16) {
                if dynamicTypeSize < .accessibility3 {
                    LoadableAvatarImage(url: message.sender.avatarURL,
                                        name: message.sender.displayName,
                                        contentID: message.sender.id,
                                        avatarSize: .user(on: .chats),
                                        mediaProvider: mediaProvider)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .accessibilityHidden(true)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    senderAndDate
                    if message.threadRootEventID != nil {
                        note(SearchInRoomTexts["search_in_thread"], icon: \.threads)
                    }
                    kindNote
                    MessageExcerpt(of: message.text, for: search).markedText
                        .font(.compound.bodyMD)
                        .foregroundStyle(.compound.textSecondary)
                        .textRenderer(MarkRenderer(color: Shade.mention.color))
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.bottom, 12)
                .rowDivider()
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
        .buttonStyle(HomeScreenRoomCellButtonStyle(isSelected: false))
        .listRowInsets(.init())
        .listRowSeparator(.hidden)
    }
    
    private var senderAndDate: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(message.isOwn ? L10n.commonYou : message.sender.disambiguatedDisplayName ?? message.sender.id)
                .font(.compound.bodyLGSemibold)
                .foregroundStyle(.compound.textPrimary)
                .lineLimit(1)
            
            Spacer()
            
            Text(message.date.formattedMinimal())
                .font(.compound.bodySM)
                .foregroundStyle(.compound.textSecondary)
        }
    }
    
    @ViewBuilder
    private var kindNote: some View {
        switch message.kind {
        case .text: EmptyView()
        case .file: note(L10n.commonFile, icon: \.attachment)
        case .image: note(L10n.commonImage, icon: \.image)
        case .video: note(L10n.commonVideo, icon: \.videoCall)
        case .audio: note(L10n.commonAudio, icon: \.audio)
        case .gallery: note(L10n.commonGallery, icon: \.image)
        case .poll: note(L10n.commonPollSummaryPrefix, icon: \.polls)
        }
    }
    
    private func note(_ text: String, icon: KeyPath<CompoundIcons, Image>) -> some View {
        HStack(spacing: 4) {
            CompoundIcon(icon, size: .xSmall, relativeTo: .compound.bodySM)
            Text(text)
                .font(.compound.bodySM)
        }
        .foregroundStyle(.compound.textSecondary)
    }
}

/// At the end of the list: how far the search has come.
private struct SearchProgressLabel: View {
    let progress: SearchInRoom.Answer.Progress
    let tryAgain: () -> Void
    
    var body: some View {
        content
            .font(.compound.bodyMD)
            .foregroundStyle(.compound.textSecondary)
            .padding(.init(top: 16, leading: 32, bottom: 16, trailing: 16))
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowInsets(.init())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.compound.bgCanvasDefault)
    }
    
    @ViewBuilder
    private var content: some View {
        switch progress {
        case .reading(let oldestDate):
            HStack(spacing: 12) {
                ProgressView()
                if let oldestDate {
                    Text(SearchInRoomTexts.reading(backTo: oldestDate))
                }
            }
        case .failed:
            VStack(alignment: .leading, spacing: 12) {
                Text(SearchInRoomTexts["search_failed"])
                Button(L10n.actionTryAgain, action: tryAgain)
                    .buttonStyle(.compound(.secondary, size: .small))
            }
        case .complete(let unreadableCount):
            VStack(alignment: .leading, spacing: 8) {
                Text(SearchInRoomTexts["search_complete"])
                if unreadableCount > 0 {
                    Text(SearchInRoomTexts.unreadable(unreadableCount))
                }
            }
        }
    }
}

// MARK: - Marks

private extension MessageExcerpt {
    /// The text with a ``Mark`` on each found word.
    var markedText: Text {
        var markedText = Text(verbatim: "")
        var index = text.startIndex
        for word in foundWords {
            markedText = markedText + Text(text[index..<word.lowerBound]) + Text(text[word])
                .font(.compound.bodyMDSemibold)
                .foregroundStyle(.compound.textPrimary)
                .customAttribute(Mark())
            index = word.upperBound
        }
        return markedText + Text(text[index...])
    }
}

private nonisolated struct Mark: TextAttribute { }

/// Draws the marks as rounded shapes. A background colour of the text itself would have corners.
private nonisolated struct MarkRenderer: TextRenderer {
    private static let inset: CGFloat = 2
    
    let color: Color
    
    var displayPadding: EdgeInsets {
        .init(top: 0, leading: Self.inset, bottom: 0, trailing: Self.inset)
    }
    
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line where run[Mark.self] != nil {
                let mark = run.typographicBounds.rect.insetBy(dx: -Self.inset, dy: 0)
                context.fill(Path(roundedRect: mark, cornerRadius: 4), with: .color(color))
            }
        }
        for line in layout {
            context.draw(line)
        }
    }
}

// MARK: - Texts

/// Our own texts, from `SearchInRoom.xcstrings`.
enum SearchInRoomTexts {
    static subscript(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: nil, table: "SearchInRoom")
    }
    
    static func reading(backTo date: Date) -> String {
        String(format: self["search_reading"], date.formatted(.dateTime.month(.wide).year()))
    }
    
    static func nothingFound(for query: String) -> String {
        String(format: self["search_nothing_found"], query.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    
    static func unreadable(_ count: Int) -> String {
        .localizedStringWithFormat(self["search_unreadable"], count)
    }
}

// MARK: - Previews

struct SearchInRoomScreen_Previews: PreviewProvider {
    private static let messages = [
        message("Ana Pop", "Ședința filialei Cluj e joi, la 18:30, la sediu.", daysAgo: 2),
        message("Radu Stan", "Eu nu ajung la ședința din Cluj. Îmi trimiteți voi pe scurt?", daysAgo: 18, threadRootEventID: "$root"),
        message("Maria Ionescu", "Am pus în Docs notițele de la ședințele din Cluj.", daysAgo: 27, isOwn: true),
        message("Ioana Marin", "Sedinta_Cluj_octombrie.pdf", daysAgo: 77, kind: .file),
        message("Radu Stan", "Mulțumesc tuturor celor care au venit la ședința de ieri, din Cluj!", daysAgo: 211)
    ]
    
    static var previews: some View {
        screen("sedinta cluj", messages: messages, progress: .reading(oldestDate: .now - 300 * 24 * 60 * 60))
            .previewDisplayName("Reading on")
        screen("sedinta cluj", messages: messages, progress: .complete(unreadableCount: 3))
            .dynamicTypeSize(.accessibility3)
            .previewDisplayName("Large text")
        screen("sedinta cluj", messages: Array(messages.prefix(2)), progress: .failed)
            .previewDisplayName("Without internet")
        screen("tipografie", messages: [], progress: .complete(unreadableCount: 3))
            .previewDisplayName("Nothing found")
        screen("tipografie", messages: [], progress: .reading(oldestDate: .now))
            .previewDisplayName("Nothing found yet")
        screen(SearchInRoom(mock: nil))
            .previewDisplayName("Nothing typed")
    }
    
    private static func screen(_ query: String, messages: [RoomMessage], progress: SearchInRoom.Answer.Progress) -> some View {
        screen(SearchInRoom(mock: .init(query: query, search: MessageSearch(query), messages: messages, progress: progress)))
    }
    
    private static func screen(_ search: SearchInRoom) -> some View {
        ElementNavigationStack {
            SearchInRoomScreen(search: search, roomName: "Discuții · Cluj", mediaProvider: MediaProviderMock(.init())) { _ in }
        }
    }
    
    private static func message(_ sender: String, _ text: String, daysAgo: Double, isOwn: Bool = false, threadRootEventID: String? = nil,
                                kind: RoomMessage.Kind = .text) -> RoomMessage {
        .init(id: text, sender: .init(id: "@\(sender):example.com", displayName: sender), isOwn: isOwn, date: .now - daysAgo * 24 * 60 * 60,
              threadRootEventID: threadRootEventID, kind: kind, text: text)
    }
}
