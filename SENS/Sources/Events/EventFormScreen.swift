//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

// MARK: - In a room

extension EnvironmentValues {
    /// Opens the form for a new event. `nil` where there are none, as in threads.
    @Entry var createEvent: (@MainActor () -> Void)?
}

extension View {
    /// Lets the composer of this room make event cards.
    func offersEvents(_ events: EventCards, room: JoinedRoomProxyProtocol) -> some View {
        modifier(OffersEventsModifier(events: events, room: room))
    }
}

private struct OffersEventsModifier: ViewModifier {
    let events: EventCards
    let room: JoinedRoomProxyProtocol
    
    @State private var form: EventForm?
    
    func body(content: Content) -> some View {
        content
            .environment(\.createEvent) {
                let info = room.infoPublisher.value
                let canMembersAnswer = info.powerLevels?.canOrdinaryMember(sendMessage: info.isEncrypted ? .roomEncrypted : .unstablePollResponse) ?? true
                form = EventForm(events: events, roomID: room.id, isForReaders: !canMembersAnswer)
            }
            .sheet(item: $form) { EventFormScreen(form: $0) }
    }
}

/// "Event" in the menu beside the composer.
struct NewEventButton: View {
    @Environment(\.createEvent) private var createEvent
    
    var body: some View {
        if let createEvent {
            Button(action: createEvent) {
                Label(EventTexts["event"], icon: \.calendar)
            }
        }
    }
}

// MARK: - Form

/// Shows the form where Element's app shows the one for polls.
final class EventFormCoordinator: CoordinatorProtocol {
    private let form: EventForm
    
    init(form: EventForm) {
        self.form = form
    }
    
    func toPresentable() -> AnyView {
        AnyView(EventFormScreen(form: form))
    }
}

struct EventFormScreen: View {
    @Bindable var form: EventForm
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    
    private var footer: String {
        EventTexts[form.isForReaders ? "event_form_footer_readers" : "event_form_footer"]
    }
    
    var body: some View {
        ElementNavigationStack {
            Form {
                titleSection
                timeSection
                onlineSection
                detailsSection
                if form.original != nil {
                    cancelSection
                }
            }
            .compoundList()
            .disabled(form.isSending)
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle(EventTexts[form.original == nil ? "event_new" : "event_change"])
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .interactiveDismissDisabled(form.isSending || form.hasChanges)
        .alert(item: $form.alertInfo)
        .onChange(of: form.isFinished) { dismiss() }
    }
    
    private var titleSection: some View {
        Section {
            ListRow(label: .plain(title: EventTexts["event_title_hint"]),
                    kind: .textField(text: $form.draft.title.shortened(to: EventCard.longestTitle)))
        } header: {
            Text(EventTexts["event_title"])
                .compoundListSectionHeader()
        }
    }
    
    private var timeSection: some View {
        Section {
            DateRow(title: EventTexts["event_start"], date: $form.draft.start, range: form.startRange)
            ListRow(label: .plain(title: EventTexts["event_has_end"]), kind: .toggle($form.draft.hasEnd))
            if form.draft.hasEnd {
                DateRow(title: EventTexts["event_end"], date: $form.draft.end, range: form.draft.start.addingTimeInterval(60)...)
            }
        } footer: {
            if let timeZoneName = form.draft.timeZoneName {
                Text(String(format: EventTexts["event_time_zone"], timeZoneName))
                    .compoundListSectionFooter()
            }
        }
        // In the time zone of the event, also when the member is somewhere else by now.
        .environment(\.timeZone, form.draft.timeZone)
    }
    
    private var onlineSection: some View {
        Section {
            ListRow(label: .plain(title: EventTexts["event_online"]), kind: .toggle($form.draft.isOnline))
            if form.draft.isOnline {
                ListRow(label: .plain(title: EventTexts["event_link_hint"]), kind: .textField(text: $form.draft.link))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                // Meet doesn't let another app make a meeting.
                ListRow(label: .action(title: EventTexts["event_open_meet"], icon: \.videoCall), kind: .button { openURL(SENSConfiguration.meetURL) })
            }
        } footer: {
            if form.draft.isOnline {
                let isUnreadable = !form.draft.link.isEmpty && MeetingLink.find(in: form.draft.link) == nil
                Text(EventTexts[isUnreadable ? "event_link_unreadable" : "event_link_footer"])
                    .compoundListSectionFooter()
            }
        }
    }
    
    private var detailsSection: some View {
        Section {
            ListRow(label: .plain(title: EventTexts["event_place_hint"]),
                    kind: .textField(text: $form.draft.place.shortened(to: EventCard.longestPlace), axis: .vertical))
            ListRow(label: .plain(title: EventTexts["event_note_hint"]),
                    kind: .textField(text: $form.draft.note.shortened(to: EventCard.longestNote), axis: .vertical))
        } header: {
            Text(EventTexts["event_details"])
                .compoundListSectionHeader()
        } footer: {
            Text(footer)
                .compoundListSectionFooter()
        }
    }
    
    private var cancelSection: some View {
        Section {
            ListRow(label: .plain(title: EventTexts["event_cancel"], role: .destructive),
                    kind: .button { form.askToCancel() })
        }
    }
    
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            ToolbarButton(role: .cancel) { form.close() }
                .disabled(form.isSending)
        }
        ToolbarItem(placement: .confirmationAction) {
            if form.isSending {
                ProgressView()
            } else {
                ToolbarButton(role: form.original == nil ? .confirm(title: L10n.actionSend) : .save) {
                    Task { await form.send() }
                }
                .disabled(!form.canSend)
            }
        }
    }
}

private struct DateRow: View {
    let title: String
    @Binding var date: Date
    let range: PartialRangeFrom<Date>
    
    var body: some View {
        ListRow(kind: .custom {
            DatePicker(title, selection: $date, in: range)
                .font(.compound.bodyLG)
                .foregroundStyle(.compound.textPrimary)
                .padding(.horizontal, ListRowPadding.horizontal)
                .padding(.vertical, 6)
        })
    }
}

private extension Binding where Value == String {
    func shortened(to length: Int) -> Self {
        .init { wrappedValue } set: { wrappedValue = String($0.prefix(length)) }
    }
}

// MARK: - Previews

struct EventFormScreen_Previews: PreviewProvider {
    static let events = EventCards(client: nil)
    static let card = EventCard(title: "Ședința filialei", start: .now + 26 * 60 * 60, end: .now + 28 * 60 * 60, timeZone: .current,
                                place: "Sediul, Str. Exemplului 1", link: "https://meet.example.com/abc-defg-hij", note: "Aduceți propunerile pentru programul de primăvară.")
    
    static var previews: some View {
        EventFormScreen(form: .init(events: events, roomID: "!room:example.com"))
            .previewDisplayName("New")
        EventFormScreen(form: .init(events: events, roomID: "!room:example.com", isForReaders: true))
            .previewDisplayName("New, most can only read")
        EventFormScreen(form: .init(events: events, roomID: "!room:example.com", original: .init(eventID: "$event", card: card, comingUserIDs: [])))
            .previewDisplayName("Change")
    }
}
