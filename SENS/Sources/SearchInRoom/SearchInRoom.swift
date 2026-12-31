//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
import Foundation
import Observation

/// Looks for messages in one conversation.
///
/// It reads the conversation back and compares the words here on the device. So it also works in encrypted conversations, and the server
/// never learns what a member looks for.
@Observable
final class SearchInRoom {
    /// What was found so far.
    nonisolated struct Answer: Equatable {
        enum Progress: Equatable {
            /// There are older messages, up to now it has read back to this date.
            case reading(oldestDate: Date?)
            /// The older messages can't be loaded, for example without internet.
            case failed
            case complete(unreadableCount: Int)
        }
        
        let query: String
        let search: MessageSearch
        /// The newest first.
        let messages: [RoomMessage]
        let progress: Progress
    }
    
    /// Messages that are read at once.
    private static let pageSize: UInt16 = 250
    /// It stops reading when it has found this many, until the member has scrolled down to them.
    private static let resultsPerStep = 30
    
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            wantedResults = Self.resultsPerStep
            hasFailed = false
            changes.yield()
        }
    }
    
    /// `nil` as long as there's nothing to look for.
    private(set) var answer: Answer?
    
    private let room: JoinedRoomProxyProtocol
    
    @ObservationIgnored private var timeline: TimelineProxyProtocol?
    @ObservationIgnored private var readMessages = ReadMessages()
    @ObservationIgnored private var wantedResults = SearchInRoom.resultsPerStep
    @ObservationIgnored private var isOnScreen = false
    @ObservationIgnored private var isReading = false
    @ObservationIgnored private var hasFailed = false
    
    /// Asks for a new answer. While one is being worked out, further changes wait and get one answer together.
    private let changes: AsyncStream<Void>.Continuation
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    
    init(room: JoinedRoomProxyProtocol) {
        self.room = room
        let (stream, changes) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        self.changes = changes
        Task { [weak self] in
            for await _ in stream {
                await self?.updateAnswer()
            }
        }
    }
    
    /// Shows an answer without a conversation.
    convenience init(mock answer: Answer?) {
        self.init(room: JoinedRoomProxyMock(.init()))
        changes.finish()
        query = answer?.query ?? ""
        self.answer = answer
    }
    
    deinit {
        changes.finish()
    }
    
    // MARK: - Screen
    
    func screenDidAppear() {
        isOnScreen = true
        readFurther()
    }
    
    /// Stops reading, also while the member looks at one of the messages.
    func screenDidDisappear() {
        isOnScreen = false
    }
    
    func scrolledToEnd() {
        wantedResults = (answer?.messages.count ?? 0) + Self.resultsPerStep
        readFurther()
    }
    
    func tryAgain() {
        hasFailed = false
        changes.yield()
    }
    
    // MARK: - Private
    
    private func updateAnswer() async {
        readMessages = await readMessages.updated(with: timeline?.timelineItemProvider.itemProxies ?? [])
        
        let query = query
        let search = MessageSearch(query)
        guard !search.isEmpty else {
            answer = nil
            return
        }
        
        let messages = await readMessages.messages(matching: search)
        let progress: Answer.Progress = if readMessages.isWhole {
            .complete(unreadableCount: readMessages.unreadableCount)
        } else {
            hasFailed ? .failed : .reading(oldestDate: readMessages.oldestDate)
        }
        let newAnswer = Answer(query: query, search: search, messages: messages, progress: progress)
        if newAnswer != answer { answer = newAnswer }
        readFurther()
    }
    
    /// Loads the next older messages if too few of the others match. As that leads to a new answer, it goes on until there are enough.
    private func readFurther() {
        guard !isReading, isOnScreen, !hasFailed, timeline == nil || needsOlderMessages else { return }
        isReading = true
        Task {
            if let timeline {
                if case .failure = await timeline.paginateBackwards(requestSize: Self.pageSize) { hasFailed = true }
            } else {
                await openTimeline()
            }
            isReading = false
            changes.yield()
        }
    }
    
    private var needsOlderMessages: Bool {
        // The timeline can also become shorter again, for example after a long time in the background.
        guard !readMessages.isWhole, let answer else { return false }
        return answer.messages.count < wantedResults
    }
    
    /// Already before anything is typed, because the last messages are on the device.
    private func openTimeline() async {
        switch await room.searchTimeline() {
        case .success(let timeline):
            self.timeline = timeline
            timeline.timelineItemProvider.updatePublisher
                .sink { [weak self] _ in self?.changes.yield() }
                .store(in: &cancellables)
        case .failure:
            hasFailed = true
        }
    }
}
