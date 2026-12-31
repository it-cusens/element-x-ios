//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// The request below an announcement: "I've read it" for the readers, and for its author how many have confirmed.
struct ReadConfirmationView: View {
    let poll: Poll
    let eventID: String?
    /// Only what it's about, for the list of pinned messages.
    let isShort: Bool
    let actionHandler: (PollViewAction) -> Void
    
    /// There's none in the list of all polls, which doesn't know who is in the conversation.
    @Environment(\.timelineContext) private var timelineContext
    /// Where only a part of the conversation is loaded.
    @State private var confirmationsFromServer: Set<String>?
    @State private var hasAskedServer = false
    private let feedbackGenerator = UIImpactFeedbackGenerator(style: .heavy)
    
    private var isComplete: Bool {
        timelineContext?.viewState.hasNewestMessages ?? true
    }
    
    /// Everyone who has confirmed, or `nil` while some of them may be missing.
    private var confirmations: Set<String>? {
        let loaded = Set(poll.votes[ReadConfirmation.answerID] ?? [])
        return isComplete ? loaded : confirmationsFromServer?.union(loaded)
    }
    
    private var hasConfirmed: Bool {
        poll.options.contains(where: \.isSelected) || confirmations?.contains(timelineContext?.viewState.ownUserID ?? "") == true
    }
    
    /// Why there's no button to confirm with.
    private var status: String? {
        if poll.hasEnded {
            ConfirmationTexts["ended"]
        } else if timelineContext?.viewState.canCurrentUserAnswerPolls == false {
            ConfirmationTexts["may_not_confirm"]
        } else {
            nil
        }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isShort {
                title(poll.question)
            } else if poll.createdByAccountOwner {
                authorContent
            } else {
                readerContent
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: 450, alignment: .leading)
        .task(id: isComplete) { await loadConfirmations() }
    }
    
    private func title(_ text: String) -> some View {
        Text(text)
            .font(.compound.bodyLGSemibold)
            .foregroundStyle(.compound.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
    
    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.compound.bodySM)
            .foregroundStyle(.compound.textSecondary)
    }
    
    /// What exactly the readers confirm. The message above can be another one, or a changed one.
    @ViewBuilder
    private var quote: some View {
        if let quote = ReadConfirmation.quote(in: poll.question), !quote.isEmpty {
            Text(verbatim: "„\(quote)”")
                .font(.compound.bodyMD)
                .foregroundStyle(.compound.textSecondary)
        }
    }
    
    // MARK: Reader
    
    @ViewBuilder
    private var readerContent: some View {
        if hasConfirmed {
            Label(ConfirmationTexts["confirmed_by_you"], icon: \.checkCircleSolid)
                .font(.compound.bodyLGSemibold)
                .foregroundStyle(.compound.textSuccessPrimary)
            if let confirmations {
                hint(ConfirmationTexts.count(confirmations.count))
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                title(ConfirmationTexts["please_confirm"])
                quote
            }
            if let status {
                hint(status)
            } else {
                Button(ConfirmationTexts["have_read"]) {
                    actionHandler(.sendResponse(answerIDs: [ReadConfirmation.answerID]))
                    feedbackGenerator.impactOccurred()
                }
                .buttonStyle(.compound(.primary, size: .large))
                hint([confirmations.flatMap { $0.isEmpty ? nil : ConfirmationTexts.count($0.count) + "." }, ConfirmationTexts["visible_to_all"]]
                    .compactMap(\.self)
                    .joined(separator: " "))
            }
        }
    }
    
    // MARK: Author
    
    @ViewBuilder
    private var authorContent: some View {
        if let timelineContext, let confirmations, let readers = timelineContext.viewState.readers(confirmations: confirmations) {
            VStack(alignment: .leading, spacing: 4) {
                title(ConfirmationTexts.confirmed(by: readers))
                quote
            }
            ReadersBar(readers: readers)
            if poll.hasEnded {
                hint(ConfirmationTexts["ended"])
            }
            Button { timelineContext.eventCardSheet = .confirmations(timelineContext.viewState.sortedByName(readers)) } label: {
                HStack(spacing: 8) {
                    Text(ConfirmationTexts[readers.missing.isEmpty ? "see_who_has" : "see_who_has_not"])
                        .font(.compound.bodyMDSemibold)
                        .foregroundStyle(.compound.textActionAccent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    CompoundIcon(\.chevronRight, size: .small, relativeTo: .compound.bodyMD)
                        .foregroundStyle(.compound.iconTertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else {
            title(poll.question)
            if let confirmations {
                hint(ConfirmationTexts.count(confirmations.count))
            } else if hasAskedServer {
                hint(ConfirmationTexts["not_all_loaded"])
            } else {
                ProgressView()
            }
        }
    }
    
    private func loadConfirmations() async {
        guard !isComplete, !isShort, let eventID, let timelineContext else { return }
        confirmationsFromServer = await timelineContext.viewState.confirmations.loadConfirmations(eventID)
        hasAskedServer = true
    }
}

private struct ReadersBar: View {
    let readers: Readers
    
    var body: some View {
        ProgressView(value: Double(readers.confirmed.count), total: Double(max(readers.count, 1)))
            .tint(.compound.iconAccentTertiary)
            .accessibilityHidden(true) // The numbers beside it say the same.
    }
}

// MARK: - List for the author

/// Who hasn't confirmed yet and who has, by branch where the server says who is from which one.
struct ReadersList: View {
    /// In the order to show them.
    let readers: Readers
    
    @EnvironmentObject private var context: TimelineViewModel.Context
    @State private var tab = Tab.missing
    /// `nil` while the server is asked.
    @State var branches: [BranchReaders]?
    
    private enum Tab: CaseIterable {
        case missing, confirmed
        
        var title: String {
            switch self {
            case .missing: ConfirmationTexts["not_yet"]
            case .confirmed: ConfirmationTexts["confirmed"]
            }
        }
        
        var emptyText: String {
            switch self {
            case .missing: ConfirmationTexts["everyone_has"]
            case .confirmed: ConfirmationTexts["nobody_has"]
            }
        }
        
        func people(in readers: Readers) -> [String] {
            switch self {
            case .missing: readers.missing
            case .confirmed: readers.confirmed
            }
        }
    }
    
    var body: some View {
        VStack(spacing: 16) {
            Text(ConfirmationTexts.confirmed(by: readers))
                .font(.compound.bodyLGSemibold)
                .foregroundStyle(.compound.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Picker("", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { tab in
                    Text(verbatim: "\(tab.title) · \(tab.people(in: readers).count)")
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) { list }
                    .padding(.bottom, 16)
            }
        }
        .padding(.top, 32)
        .task {
            guard branches == nil else { return }
            branches = await readers.byBranch(context.viewState.confirmations.loadBranches())
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.compound.bgCanvasDefault)
        .presentationDragIndicator(.visible)
    }
    
    @ViewBuilder
    private var list: some View {
        let people = tab.people(in: readers)
        if people.isEmpty {
            Text(tab.emptyText)
                .font(.compound.bodyMD)
                .foregroundStyle(.compound.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(16)
        } else if let branches {
            if branches.isEmpty {
                rows(for: people)
            } else {
                ForEach(branches.filter { !tab.people(in: $0.readers).isEmpty }) { branch in
                    BranchRow(branch: branch) { rows(for: tab.people(in: branch.readers)) }
                }
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(16)
        }
    }
    
    private func rows(for userIDs: [String]) -> some View {
        ForEach(userIDs, id: \.self) { userID in
            ReaderRow(userID: userID, member: context.viewState.members[userID], mediaProvider: context.mediaProvider)
        }
    }
}

/// A branch with how many have confirmed there. Opens the names.
private struct BranchRow<People: View>: View {
    let branch: BranchReaders
    @ViewBuilder let people: () -> People
    
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isExpanded = false
    
    var body: some View {
        VStack(spacing: 0) {
            Button { withAnimation { isExpanded.toggle() } } label: { header }
                .buttonStyle(.plain)
                .accessibilityValue(isExpanded ? L10n.a11yStateExpanded : L10n.a11yStateCollapsed)
            if isExpanded {
                LazyVStack(alignment: .leading, spacing: 0, content: people)
            }
            Divider()
        }
    }
    
    private var header: some View {
        HStack(spacing: 12) {
            VStack(spacing: 8) {
                titleLayout {
                    Text(branch.title)
                        .font(.compound.bodyLGSemibold)
                        .foregroundStyle(.compound.textPrimary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(ConfirmationTexts.confirmed(by: branch.readers))
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                        .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                }
                ReadersBar(readers: branch.readers)
            }
            CompoundIcon(\.chevronDown, size: .small, relativeTo: .compound.bodyLG)
                .foregroundStyle(.compound.iconTertiary)
                .rotationEffect(.degrees(isExpanded ? 180 : 0))
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .contentShape(.rect)
    }
    
    /// Side by side, very large text would break the words apart.
    private var titleLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
    }
}

/// Someone in the conversation, with their office, because an author may want to ask whoever leads a branch.
private struct ReaderRow: View {
    let userID: String
    let member: RoomMemberState?
    let mediaProvider: MediaProviderProtocol?
    
    var body: some View {
        HStack(spacing: 12) {
            LoadableAvatarImage(url: member?.avatarURL,
                                name: member?.displayName,
                                contentID: userID,
                                avatarSize: .user(on: .readReceiptSheet),
                                mediaProvider: mediaProvider)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(member?.displayName ?? ShortAddress.of(userID))
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(.compound.textPrimary)
                Text(Roles.shared.of(userID).first ?? ShortAddress.of(userID))
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .padding(.vertical, 8)
        .padding(.horizontal, 16)
    }
}

// MARK: - Texts

/// Our own texts, from `Confirmations.xcstrings`.
nonisolated enum ConfirmationTexts {
    static subscript(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: nil, table: "Confirmations")
    }
    
    /// For example "312 people have confirmed".
    static func count(_ count: Int) -> String {
        String(localized: "count \(count)", table: "Confirmations")
    }
    
    /// For example "312 of 578 have confirmed".
    static func confirmed(by readers: Readers) -> String {
        String(format: self[readers.confirmed.count == 1 ? "one_of_all_confirmed" : "some_of_all_confirmed"], readers.confirmed.count, readers.count)
    }
}

private extension BranchReaders {
    var title: String {
        switch branch {
        case .named(let name): name
        case .severalBranches: ConfirmationTexts["several_branches"]
        case .noBranch: ConfirmationTexts["no_branch"]
        }
    }
}

// MARK: - Previews

struct ReadConfirmationView_Previews: PreviewProvider {
    static let viewModel = TimelineViewModel.mock
    static let readers = Readers(["@alice:matrix.org", "@bob:matrix.org", "@charlie:matrix.org"], confirmations: ["@bob:matrix.org"])
    
    static var previews: some View {
        preview(.mockConfirmation(votes: ["@alice:matrix.org", "@bob:matrix.org"]))
            .previewDisplayName("Not confirmed yet")
        preview(.mockConfirmation(votes: ["@alice:matrix.org", RoomMemberProxyMock.mockMe.userID], ownUserID: RoomMemberProxyMock.mockMe.userID))
            .previewDisplayName("Confirmed")
        preview(.mockConfirmation(endDate: .mock))
            .previewDisplayName("Ended")
        preview(.mockConfirmation(votes: ["@alice:matrix.org"], createdByAccountOwner: true))
            .previewDisplayName("Mine")
        preview(.mockConfirmation(), isShort: true)
            .previewDisplayName("Pinned")
        ReadersList(readers: readers, branches: [])
            .environmentObject(viewModel.context)
            .previewDisplayName("List by name")
        ReadersList(readers: readers, branches: readers.byBranch(["Filiala Cluj": ["@alice:matrix.org", "@bob:matrix.org"]]))
            .environmentObject(viewModel.context)
            .previewDisplayName("List by branch")
    }
    
    private static func preview(_ poll: Poll, isShort: Bool = false) -> some View {
        ReadConfirmationView(poll: poll, eventID: nil, isShort: isShort) { _ in }
            .padding(12)
            .background(.compound.bgSubtleSecondary, in: .rect(cornerRadius: 12))
            .padding()
            .environment(\.timelineContext, viewModel.context)
    }
}

extension Poll {
    /// A request for confirmation for previews and tests.
    static func mockConfirmation(of text: String = "Ședința se mută pe sâmbătă, la 10:00.", votes: [String] = [], ownUserID: String = "",
                                 endDate: Date? = nil, createdByAccountOwner: Bool = false) -> Poll {
        let options = ReadConfirmation.answers.map { id, text in
            Poll.Option(id: id, text: text, votes: votes.count, allVotes: votes.count, isSelected: votes.contains(ownUserID), isWinning: false)
        }
        return Poll(question: ReadConfirmation.question(about: text), kind: .disclosed, maxSelections: 1, options: options,
                    votes: [ReadConfirmation.answerID: votes], endDate: endDate, createdByAccountOwner: createdByAccountOwner,
                    isReadConfirmation: true)
    }
}
