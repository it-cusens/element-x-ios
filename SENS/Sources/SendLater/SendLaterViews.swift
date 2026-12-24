//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

// MARK: - In a room

extension View {
    /// Shows planned messages in a room, and lets its composer plan them.
    func sendLater(_ sendLater: SendLater) -> some View {
        modifier(SendLaterModifier(sendLater: sendLater))
    }
    
    /// Offers "Send later" to those who hold the send button.
    func offersSendLater(_ composer: ComposerToolbarViewState) -> some View {
        modifier(SendLaterMenuModifier(composer: composer))
    }
}

private struct SendLaterModifier: ViewModifier {
    @Bindable var sendLater: SendLater
    
    @Environment(\.scenePhase) private var scenePhase
    
    func body(content: Content) -> some View {
        content
            .environment(sendLater)
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await sendLater.planned.load()
            }
            .sheet(isPresented: $sendLater.isChoosingTime) {
                PlannedTimePicker(planned: sendLater.planned, roomID: sendLater.roomID) { sendLater.send(at: $0) }
            }
            .sheet(isPresented: $sendLater.isShowingMessages) {
                sendLater.messagesDidClose()
            } content: {
                PlannedMessagesList(sendLater: sendLater, showsRooms: false)
            }
    }
}

private struct SendLaterMenuModifier: ViewModifier {
    let composer: ComposerToolbarViewState
    
    @Environment(SendLater.self) private var sendLater: SendLater?
    
    func body(content: Content) -> some View {
        if let sendLater {
            content
                .contentShape(.contextMenuPreview, Circle())
                .contextMenu { SendLaterButton(sendLater: sendLater, composer: composer) }
        } else {
            content
        }
    }
}

/// "Send later" in a menu, for the message in the composer.
struct SendLaterButton: View {
    let sendLater: SendLater?
    let composer: ComposerToolbarViewState
    
    var body: some View {
        if let sendLater, sendLater.isOffered(for: composer) {
            Button { sendLater.chooseTime() } label: {
                Label(SendLaterTexts["send_later"], icon: \.time)
            }
            .disabled(composer.sendButtonDisabled)
        }
    }
}

/// The line above the composer that leads to the planned messages of the room.
struct PlannedMessagesBar: View {
    @Environment(SendLater.self) private var sendLater: SendLater?
    
    var body: some View {
        if let sendLater, let first = sendLater.messages.first {
            Button { sendLater.isShowingMessages = true } label: {
                HStack(spacing: 8) {
                    CompoundIcon(first.wasNotSent ? \.errorSolid : \.time, size: .small, relativeTo: .compound.bodyMD)
                        .foregroundStyle(first.wasNotSent ? .compound.iconCriticalPrimary : .compound.iconSecondary)
                    Text(title(first: first, count: sendLater.messages.count))
                        .font(.compound.bodyMD)
                        .foregroundStyle(first.wasNotSent ? .compound.textCriticalPrimary : .compound.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    CompoundIcon(\.chevronRight, size: .small, relativeTo: .compound.bodyMD)
                        .foregroundStyle(.compound.iconTertiary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .background(.compound.bgCanvasDefault)
            .overlay(alignment: .top) { Divider() }
        }
    }
    
    private func title(first: PlannedMessage, count: Int) -> String {
        if first.wasNotSent {
            SendLaterTexts["planned_message_not_sent"]
        } else if count == 1 {
            String(format: SendLaterTexts["planned_message_at"], first.dateText)
        } else {
            String(format: SendLaterTexts["planned_messages_count"], count)
        }
    }
}

// MARK: - In the settings

/// Leads to the planned messages of all rooms, for those who don't remember where they planned one.
struct PlannedMessagesRow: View {
    @Environment(SendLater.self) private var sendLater: SendLater?
    @State private var isShowingMessages = false
    
    var body: some View {
        if let sendLater {
            ListRow(label: .default(title: SendLaterTexts["planned_messages"], icon: \.time),
                    details: details(for: sendLater.messages).map { .title($0) },
                    kind: .navigationLink { isShowingMessages = true })
                .task { await sendLater.planned.load() }
                .sheet(isPresented: $isShowingMessages) {
                    PlannedMessagesList(sendLater: sendLater, showsRooms: true)
                }
        }
    }
    
    private func details(for messages: [PlannedMessage]) -> String? {
        let notSent = messages.count { $0.wasNotSent }
        guard notSent == 0 else { return "\(SendLaterTexts["planned_messages_not_sent"]): \(notSent)" }
        return messages.isEmpty ? nil : String(messages.count)
    }
}

// MARK: - Sheets

struct PlannedTimePicker: View {
    let planned: PlannedMessages
    let roomID: String?
    let choose: (Date) -> Void
    
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var isEncryptedGroup: Bool
    /// Room for the whole footer, also on the smallest iPhone, where half of the screen is too little.
    @ScaledMetric(relativeTo: .footnote) private var height: CGFloat = 480
    private let range: ClosedRange<Date>
    
    /// - Parameters:
    ///   - planned: Says how far ahead the server lets members plan.
    ///   - roomID: Where the message goes.
    ///   - date: The time to start with, if there's one already.
    ///   - isEncryptedGroup: Shows at once that not everyone may be able to read the message, for previews.
    ///   - choose: What to do with the time that the member chose.
    init(planned: PlannedMessages, roomID: String?, date: Date? = nil, isEncryptedGroup: Bool = false, choose: @escaping (Date) -> Void) {
        let range = ClosedRange<Date>.plannable(longestDelay: planned.longestDelay ?? 0)
        let oldDate = date.flatMap { range.contains($0) ? $0 : nil }
        _date = State(initialValue: oldDate ?? range.suggestedDate())
        _isEncryptedGroup = State(initialValue: isEncryptedGroup)
        self.range = range
        self.planned = planned
        self.roomID = roomID
        self.choose = choose
    }
    
    private var footer: String {
        let latest = String(format: SendLaterTexts["send_later_footer"], range.upperBound.plannedDateText)
        return isEncryptedGroup ? SendLaterTexts["send_later_footer_encrypted"] + "\n\n" + latest : latest
    }
    
    var body: some View {
        ElementNavigationStack {
            Form {
                Section {
                    ListRow(kind: .custom {
                        DatePicker(SendLaterTexts["send_later"], selection: $date, in: range)
                            .datePickerStyle(.wheel)
                            .labelsHidden()
                            .frame(maxWidth: .infinity)
                    })
                } footer: {
                    Text(footer)
                        .compoundListSectionFooter()
                }
            }
            .compoundList()
            .navigationTitle(SendLaterTexts["send_later"])
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ToolbarButton(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ToolbarButton(role: .confirm(title: SendLaterTexts["send_later_confirm"])) {
                        dismiss()
                        choose(date.roundedToMinute)
                    }
                }
            }
        }
        .presentationDetents([.height(height), .large])
        .task {
            guard let roomID, await planned.isEncryptedGroup(roomID) else { return }
            isEncryptedGroup = true
        }
    }
}

struct PlannedMessagesList: View {
    let sendLater: SendLater
    let showsRooms: Bool
    
    @Environment(\.dismiss) private var dismiss
    @State private var messageForNewTime: PlannedMessage?
    
    private var notSent: [PlannedMessage] {
        sendLater.messages.filter(\.wasNotSent)
    }
    
    private var planned: [PlannedMessage] {
        sendLater.messages.filter { !$0.wasNotSent }
    }
    
    private var footer: String {
        switch sendLater.planned.loadState {
        case .loading: L10n.commonLoading
        case .failed: SendLaterTexts["planned_messages_not_loaded"]
        case .loaded where planned.isEmpty: SendLaterTexts["planned_messages_none"]
        case .loaded: SendLaterTexts[showsRooms ? "planned_messages_footer_all_rooms" : "planned_messages_footer"]
        }
    }
    
    var body: some View {
        ElementNavigationStack {
            Form {
                if !notSent.isEmpty {
                    Section {
                        ForEach(notSent, content: row)
                    } header: {
                        Text(SendLaterTexts["planned_messages_not_sent"])
                            .compoundListSectionHeader()
                    } footer: {
                        Text(SendLaterTexts["planned_messages_not_sent_footer"])
                            .compoundListSectionFooter()
                    }
                }
                
                Section {
                    ForEach(planned, content: row)
                } footer: {
                    Text(footer)
                        .compoundListSectionFooter()
                }
            }
            .compoundList()
            .navigationTitle(SendLaterTexts["planned_messages"])
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ToolbarButton(role: .close) { dismiss() }
                }
            }
            .refreshable { await sendLater.planned.load() }
        }
        .task { await sendLater.planned.load() }
        .sheet(item: $messageForNewTime) { message in
            PlannedTimePicker(planned: sendLater.planned, roomID: message.roomID, date: message.date) { date in
                Task { await sendLater.changeTime(of: message, to: date) }
            }
        }
    }
    
    private func row(_ message: PlannedMessage) -> some View {
        ListRow(kind: .custom {
            Menu {
                actions(for: message)
            } label: {
                PlannedMessageLabel(message: message, roomName: showsRooms ? sendLater.planned.roomName(of: message) : nil)
            }
            .buttonStyle(.plain)
        })
    }
    
    @ViewBuilder
    private func actions(for message: PlannedMessage) -> some View {
        if message.content != nil, sendLater.canChangeText, !message.wasNotSent {
            Button { sendLater.changeText(of: message) } label: {
                Label(SendLaterTexts["planned_message_change_text"], icon: \.edit)
            }
        }
        if message.content != nil, sendLater.planned.longestDelay != nil {
            Button { messageForNewTime = message } label: {
                Label(SendLaterTexts[message.wasNotSent ? "planned_message_plan_again" : "planned_message_change_time"], icon: \.time)
            }
        }
        if let content = message.content {
            Button { UIPasteboard.general.string = content.text } label: {
                Label(L10n.actionCopyText, icon: \.copy)
            }
        }
        Button(role: .destructive) {
            Task { await sendLater.cancel(message) }
        } label: {
            Label(SendLaterTexts[message.wasNotSent ? "planned_message_delete" : "planned_message_cancel"], icon: \.delete)
        }
    }
}

private struct PlannedMessageLabel: View {
    let message: PlannedMessage
    let roomName: String?
    
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let roomName {
                    Text(roomName)
                        .font(.compound.bodySMSemibold)
                        .foregroundStyle(.compound.textSecondary)
                }
                if let content = message.content {
                    Text(formatted(content))
                        .font(.compound.bodyLG)
                        .foregroundStyle(.compound.textPrimary)
                        .lineLimit(4)
                } else {
                    Text(SendLaterTexts["planned_message_encrypted"])
                        .font(.compound.bodyMD)
                        .foregroundStyle(.compound.textSecondary)
                }
                Text(message.dateText)
                    .font(.compound.bodyMD)
                    .foregroundStyle(message.wasNotSent ? .compound.textCriticalPrimary : .compound.textSecondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            
            CompoundIcon(\.overflowHorizontal)
                .foregroundStyle(.compound.iconTertiary)
        }
        .padding(ListRowPadding.insets)
        .contentShape(.rect)
    }
    
    /// With bold and italic words, as the others will see them.
    private func formatted(_ content: PlannedMessage.Content) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var text = try? AttributedString(markdown: content.body, options: options) else { return .init(content.body) }
        text.link = nil // A tap opens the menu.
        return text
    }
}

// MARK: - Texts

/// Our own texts, from `SendLater.xcstrings`.
enum SendLaterTexts {
    static subscript(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: nil, table: "SendLater")
    }
}

private extension PlannedMessage {
    var dateText: String {
        date.plannedDateText
    }
}

private extension Date {
    /// For example "tomorrow, 08:00".
    var plannedDateText: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: self)
    }
}

// MARK: - Previews

struct SendLaterViews_Previews: PreviewProvider {
    static let planned = [message("Bună dimineața! Ne vedem azi la 18:00 la sediu.", at: 9 * 60), message("Nu uitați de **actele** pentru înscriere.", at: 13 * 60)]
    static let encrypted = PlannedMessage(id: "encrypted", roomID: "!room:example.com", date: .now + 10 * 60 * 60)
    static let notSent = [message("Mâine începem la 10.", at: -60, wasNotSent: true)]
    
    static var previews: some View {
        PlannedTimePicker(planned: .init(mock: []), roomID: nil) { _ in }
            .previewDisplayName("Choosing a time")
        PlannedTimePicker(planned: .init(mock: []), roomID: nil, isEncryptedGroup: true) { _ in }
            .previewDisplayName("Choosing a time, encrypted")
        PlannedMessagesList(sendLater: sendLater(notSent + [planned[0], encrypted, planned[1]]), showsRooms: false)
            .previewDisplayName("Planned messages")
        PlannedMessagesList(sendLater: sendLater([]), showsRooms: true)
            .previewDisplayName("Nothing planned")
        VStack(spacing: 24) {
            PlannedMessagesBar().environment(sendLater([planned[0]]))
            PlannedMessagesBar().environment(sendLater(planned))
            PlannedMessagesBar().environment(sendLater(notSent + planned))
        }
        .previewDisplayName("Above the composer")
        Form { PlannedMessagesRow().environment(sendLater(planned)) }
            .compoundList()
            .previewDisplayName("In the settings")
    }
    
    private static func message(_ text: String, at minutes: Double, wasNotSent: Bool = false) -> PlannedMessage {
        .init(id: text, roomID: "!room:example.com", date: .now + minutes * 60, content: .init(body: text), wasNotSent: wasNotSent)
    }
    
    private static func sendLater(_ messages: [PlannedMessage]) -> SendLater {
        SendLater(PlannedMessages(mock: messages), userIndicatorController: UserIndicatorControllerMock())
    }
}
