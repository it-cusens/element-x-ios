//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// The threads that the messages in a conversation have started, from the server.
///
/// The library keeps older messages on the phone without saying that they started a thread. So once the app is opened again,
/// nothing in the conversation would lead to the replies.
final class RoomThreads {
    private let roomID: String
    private let threads: MemberThreads
    
    /// For each thread the library's summary at the time the server gave its answer, so that it's asked once per change.
    private var answered: [String: (summary: TimelineItemThreadSummary?, date: Date)] = [:]
    
    private var isLoading = false
    private var hasMore = true
    private var nextPage: String?
    /// The time of the oldest message to load threads for.
    private var wantedDate = Date.distantFuture
    /// All threads with newer replies than this have loaded.
    private var loadedDate = Date.distantFuture
    
    init(roomID: String, threads: MemberThreads) {
        self.roomID = roomID
        self.threads = threads
    }
    
    /// Loads the threads that a message since a certain time can have started. Their replies are newer, so the server's order by
    /// the newest reply tells when to stop.
    /// - Parameter date: The time of the oldest message in the conversation.
    /// - Returns: The threads that weren't loaded yet, by the ID of the message that started them.
    func load(since date: Date) async -> [String: ThreadOnServer] {
        wantedDate = min(wantedDate, date)
        guard let requests = threads.requests, !isLoading else { return [:] }
        
        isLoading = true
        defer { isLoading = false }
        
        var loadedThreads: [String: ThreadOnServer] = [:]
        while hasMore, loadedDate >= wantedDate {
            do {
                let page = try await requests.threads(roomID: roomID, page: nextPage)
                loadedThreads.merge(page.threads) { $1 }
                nextPage = page.nextPage
                hasMore = nextPage != nil
                loadedDate = page.threads.values.map(\.latestReply.date).min() ?? loadedDate
            } catch {
                MXLog.error("[SENS] Couldn't ask for the threads in \(roomID): \(error)")
                break
            }
        }
        
        for eventID in loadedThreads.keys where answered[eventID] == nil {
            answered[eventID] = (nil, .now)
        }
        return loadedThreads
    }
    
    /// Asks the server about the thread that a message started. The newest reply can be edited or removed, so a while later it
    /// asks again.
    /// - Parameter summary: What the library knows about the thread.
    /// - Returns: `nil` if nothing can have changed since the last answer, or without an answer.
    func thread(_ eventID: String, summary: TimelineItemThreadSummary?) async -> ThreadOnServer? {
        if let last = answered[eventID], last.summary == summary, last.date.timeIntervalSinceNow > -60 { return nil }
        
        answered[eventID] = (summary, .now)
        let thread = await threads.threadOnServer(eventID, roomID: roomID)
        if thread == nil {
            answered[eventID] = nil // Asks again when the message comes back into view.
        }
        return thread
    }
}
