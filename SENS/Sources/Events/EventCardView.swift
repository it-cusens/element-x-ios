//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// An event in the conversation: when and where it is, who's coming, and "I'm coming" and "I can't" for the member's own answer.
struct EventCardView: View {
    let card: EventCard
    let poll: Poll
    let sender: TimelineItemSender
    /// Only what and when, and how to join online, for the list of pinned messages.
    let isShort: Bool
    let actionHandler: (PollViewAction) -> Void
    
    /// There's none in the list of all polls, which knows no names and shows no sheets.
    @Environment(\.timelineContext) private var timelineContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let feedbackGenerator = UIImpactFeedbackGenerator(style: .heavy)
    
    private var answers: EventAnswers {
        EventAnswers(votes: poll.votes)
    }
    
    private var canAnswer: Bool {
        timelineContext?.viewState.canCurrentUserAnswerPolls ?? true
    }
    
    /// Why there are no buttons to answer with.
    private var status: String? {
        if card.isCancelled {
            EventTexts["event_cancelled"]
        } else if card.isClosed {
            EventTexts["event_over"]
        } else if poll.hasEnded {
            EventTexts["event_closed"]
        } else if !canAnswer {
            EventTexts["event_may_not_answer"]
        } else {
            nil
        }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                title
                EventDetails(card: card, isShort: isShort)
            }
            if let status, !isShort || card.isClosed {
                Text(status)
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(card.isCancelled ? .compound.textCriticalPrimary : .compound.textSecondary)
            }
            if !isShort {
                if status == nil {
                    answerButtons
                }
                if !answers.isEmpty {
                    people
                }
                otherButtons
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: 450, alignment: .leading)
    }
    
    private var title: some View {
        Text(card.title)
            .font(.compound.bodyLGSemibold)
            .foregroundStyle(.compound.textPrimary)
            .strikethrough(card.isCancelled)
            .accessibilityLabel(accessibilityTitle)
            .accessibilityAddTraits(.isHeader)
    }
    
    private var accessibilityTitle: String {
        let senderName = poll.createdByAccountOwner ? L10n.commonYou : sender.disambiguatedDisplayName ?? ShortAddress.of(sender.id)
        return "\(senderName), \(EventTexts["event"]): \(card.title)"
    }
    
    private var answerButtons: some View {
        // One below the other where large letters don't leave enough room.
        let layout = dynamicTypeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            ForEach(EventCard.Answer.allCases, id: \.self) { answer in
                answerButton(answer)
            }
        }
    }
    
    private func answerButton(_ answer: EventCard.Answer) -> some View {
        let isSelected = poll.options.contains { $0.id == answer.rawValue && $0.isSelected }
        return Button {
            guard !isSelected else { return }
            actionHandler(.sendResponse(answerIDs: [answer.rawValue]))
            feedbackGenerator.impactOccurred()
        } label: {
            HStack(spacing: 4) {
                if isSelected {
                    CompoundIcon(\.check, size: .small, relativeTo: .compound.bodyLGSemibold)
                }
                Text(answer.title)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.compound(isSelected ? .primary : .secondary, size: .medium))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
    
    // MARK: People
    
    @ViewBuilder
    private var people: some View {
        if let timelineContext {
            Button { timelineContext.eventCardSheet = .people(answers) } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        counts
                        if !answers.coming.isEmpty {
                            Text(EventAnswers.shortList(of: names(in: timelineContext)))
                                .font(.compound.bodySM)
                                .foregroundStyle(.compound.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    CompoundIcon(\.chevronRight, size: .small, relativeTo: .compound.bodyMD)
                        .foregroundStyle(.compound.iconTertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(EventTexts["event_people"])
        } else {
            counts
        }
    }
    
    private var counts: some View {
        Text(EventCard.Answer.allCases.map { $0.title(count: answers[$0].count) }.joined(separator: " · "))
            .font(.compound.bodyMDSemibold)
            .foregroundStyle(.compound.textPrimary)
    }
    
    private func names(in timelineContext: TimelineViewModel.Context) -> [String] {
        let ownUserID = timelineContext.viewState.ownUserID
        let others = answers.coming.filter { $0 != ownUserID }.map { timelineContext.viewState.members[$0]?.displayName ?? ShortAddress.of($0) }
        return answers.coming.contains(ownUserID) ? [L10n.commonYou] + others : others
    }
    
    // MARK: Other buttons
    
    private var otherButtons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 24) { otherButtonsContent }
            VStack(alignment: .leading, spacing: 8) { otherButtonsContent }
        }
        .buttonStyle(.compound(.textLink, size: .small))
    }
    
    @ViewBuilder
    private var otherButtonsContent: some View {
        if let timelineContext, !card.isClosed {
            Button(EventTexts["event_add_to_calendar"]) { timelineContext.eventCardSheet = .calendar(card) }
                .padding(.vertical, 4)
        }
        // Also if someone has ended the poll with another app: the message to the others still goes out.
        if poll.createdByAccountOwner, !card.isClosed {
            Button(L10n.actionEdit) { actionHandler(.edit) }
                .padding(.vertical, 4)
        }
    }
}

/// When, where, and the note.
private struct EventDetails: View {
    let card: EventCard
    let isShort: Bool
    
    @Environment(\.timeZone) private var timeZone
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row(\.time) {
                Text(card.timeText(timeZone: timeZone))
                    .foregroundStyle(.compound.textPrimary)
                if let timeTextAtOrigin = card.timeTextAtOrigin(comparedTo: timeZone) {
                    Text(timeTextAtOrigin)
                        .foregroundStyle(.compound.textSecondary)
                }
            }
            if !isShort, !card.place.isEmpty {
                row(\.locationPin) {
                    Text(card.place.withLinks)
                        .foregroundStyle(.compound.textPrimary)
                }
            }
            if let link = card.linkToJoin {
                row(\.videoCall) { joinLink(link) }
            }
            if !isShort, !card.note.isEmpty {
                Text(card.note.withLinks)
                    .foregroundStyle(.compound.textPrimary)
            }
        }
        .font(.compound.bodyMD)
        .tint(.compound.textLinkExternal)
    }
    
    /// Names the website, because any member can put any link into a card.
    private func joinLink(_ link: URL) -> some View {
        Link(destination: link) {
            VStack(alignment: .leading, spacing: 0) {
                Text(EventTexts["event_join"])
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(.compound.textLinkExternal)
                Text(link.host() ?? "")
                    .foregroundStyle(.compound.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            .contentShape(.rect)
        }
    }
    
    private func row(_ icon: KeyPath<CompoundIcons, Image>, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 8) {
            CompoundIcon(icon, size: .small, relativeTo: .compound.bodyMD)
                .foregroundStyle(.compound.iconSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0, content: content)
        }
    }
}

// MARK: - Sheets

/// What our cards open. The timeline shows it, because the card itself goes away when it's scrolled off the screen.
enum EventCardSheet: Identifiable {
    case people(EventAnswers)
    case calendar(EventCard)
    /// Who has confirmed an announcement, for its author.
    case confirmations(Readers)
    
    var id: Int {
        switch self {
        case .people: 0
        case .calendar: 1
        case .confirmations: 2
        }
    }
}

struct EventCardSheetView: View {
    let sheet: EventCardSheet
    
    var body: some View {
        switch sheet {
        case .people(let answers): EventPeople(answers: answers)
        case .calendar(let card): CalendarPage(card: card).ignoresSafeArea()
        case .confirmations(let readers): ReadersList(readers: readers)
        }
    }
}

private struct EventPeople: View {
    let answers: EventAnswers
    @EnvironmentObject private var context: TimelineViewModel.Context
    
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(EventCard.Answer.allCases, id: \.self) { answer in
                    if !answers[answer].isEmpty {
                        Text(answer.title(count: answers[answer].count))
                            .font(.compound.bodyLGSemibold)
                            .foregroundStyle(.compound.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                            .padding(.horizontal, 16)
                            .padding(.top, 24)
                            .padding(.bottom, 8)
                        ForEach(answers[answer], id: \.self) { userID in
                            ReadReceiptCell(readReceipt: .init(userID: userID, formattedTimestamp: nil),
                                            memberState: context.viewState.members[userID],
                                            mediaProvider: context.mediaProvider)
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.compound.bgCanvasDefault)
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Texts

/// Our own texts, from `Events.xcstrings`.
nonisolated enum EventTexts {
    static subscript(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: nil, table: "Events")
    }
}

extension EventCard.Answer {
    /// In the language of this phone.
    var title: String {
        switch self {
        case .coming: EventTexts["event_coming"]
        case .notComing: EventTexts["event_not_coming"]
        }
    }
    
    /// For example "Coming: 5".
    func title(count: Int) -> String {
        switch self {
        case .coming: String(format: EventTexts["event_coming_count"], count)
        case .notComing: String(format: EventTexts["event_not_coming_count"], count)
        }
    }
}

private extension String {
    /// With web addresses to tap on.
    var withLinks: AttributedString {
        var text = AttributedString(self)
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        for match in detector?.matches(in: self, range: NSRange(startIndex..., in: self)) ?? [] {
            guard let url = match.url, ["http", "https"].contains(url.scheme?.lowercased()),
                  let stringRange = Range(match.range, in: self), let range = Range(stringRange, in: text) else { continue }
            text[range].link = url
        }
        return text
    }
}

// MARK: - Previews

struct EventCardView_Previews: PreviewProvider {
    static let viewModel = TimelineViewModel.mock
    static let meeting = EventCard(title: "Ședința filialei", start: .now + 26 * 60 * 60, end: .now + 28 * 60 * 60, timeZone: .romania,
                                   place: "Sediul, Str. Exemplului 1", link: "https://meet.example.com/abc-defg-hij",
                                   note: "Aduceți propunerile: https://example.com/propuneri")
    static let short = EventCard(title: "Protest", start: .now + 50 * 60 * 60, timeZone: .romania)
    static let abroad = EventCard(title: "Întâlnirea diasporei", start: .now + 50 * 60 * 60, timeZone: TimeZone(identifier: "America/New_York") ?? .gmt)
    static let over = EventCard(title: "Ședința filialei", start: .now - 26 * 60 * 60, timeZone: .romania)
    
    static var cancelled: EventCard {
        var card = meeting
        card.isCancelled = true
        return card
    }
    
    static var previews: some View {
        preview(poll(meeting, coming: ["@alice:matrix.org", "@bob:matrix.org", "@charlie:matrix.org", "@dan:matrix.org", RoomMemberProxyMock.mockMe.userID],
                     notComing: ["@eve:matrix.org"], isMine: true))
            .previewDisplayName("Mine, with answers")
        preview(poll(short))
            .previewDisplayName("Nobody has answered")
        preview(poll(abroad, notComing: [RoomMemberProxyMock.mockMe.userID]))
            .previewDisplayName("Another time zone, can't come")
        preview(poll(cancelled, coming: ["@alice:matrix.org"]))
            .previewDisplayName("Cancelled")
        preview(poll(over, coming: ["@alice:matrix.org", "@bob:matrix.org"]))
            .previewDisplayName("Over")
        preview(poll(meeting), isShort: true)
            .previewDisplayName("Pinned")
    }
    
    private static func poll(_ card: EventCard, coming: [String] = [], notComing: [String] = [], isMine: Bool = false) -> Poll {
        .mock(card, coming: coming, notComing: notComing, ownUserID: RoomMemberProxyMock.mockMe.userID, createdByAccountOwner: isMine)
    }
    
    @ViewBuilder
    private static func preview(_ poll: Poll, isShort: Bool = false) -> some View {
        if let card = poll.eventCard {
            EventCardView(card: card, poll: poll, sender: .test, isShort: isShort) { _ in }
                .padding(12)
                .background(.compound.bgSubtleSecondary, in: .rect(cornerRadius: 12))
                .padding()
                .environment(\.timelineContext, viewModel.context)
        }
    }
}

extension Poll {
    /// Whether others have answered a card of this member's that is still open. Then it can't be deleted, only cancelled, which tells them.
    var isAwaitedEvent: Bool {
        guard createdByAccountOwner, let eventCard, !eventCard.isClosed else { return false }
        return options.contains { $0.votes > ($0.isSelected ? 1 : 0) }
    }
    
    /// An event card for previews and tests.
    static func mock(_ card: EventCard, coming: [String] = [], notComing: [String] = [], ownUserID: String = "",
                     createdByAccountOwner: Bool = false) -> Poll {
        let votes = [EventCard.Answer.coming.rawValue: coming, EventCard.Answer.notComing.rawValue: notComing]
        let options = EventCard.Answer.allCases.map { answer in
            Poll.Option(id: answer.rawValue, text: answer.words, votes: votes[answer.rawValue]?.count ?? 0, allVotes: coming.count + notComing.count,
                        isSelected: votes[answer.rawValue]?.contains(ownUserID) == true, isWinning: false)
        }
        return Poll(question: card.words, kind: .disclosed, maxSelections: 1, options: options, votes: votes, endDate: nil,
                    createdByAccountOwner: createdByAccountOwner, eventCard: card)
    }
}
