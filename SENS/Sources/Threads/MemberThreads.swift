//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
import Foundation
import MatrixRustSDK

/// What Element's library doesn't tell the app about threads: which ones have unread replies, and how many replies there
/// are.
///
/// Unread replies don't count for their room, and the library's Swift interface doesn't pass on the numbers it has for each
/// thread. So the app asks the server when it starts to sync and then at most once a minute. In between it adds the replies
/// that the library reports, so that a mark shows at once. The library reports only the last one when several messages arrive
/// together, and nothing about threads that were read on another device: the next answer puts that right.
final class MemberThreads {
    struct Unread: Equatable {
        var notifications: UInt = 0
        var mentions: UInt = 0
    }
    
    /// A reply that the member should be told about.
    nonisolated struct Reply {
        let eventID: String
        let threadRootEventID: String
        let roomID: String
        /// In whole seconds, like all times here, because the timeline and the server's clock know no others.
        let date: Date
        let isMention: Bool
    }
    
    /// For each room its threads with unread replies, by the ID of the message that started the thread.
    typealias UnreadThreads = [String: [String: Unread]]
    
    let requests: MemberRequests?
    
    /// Whether the server has answered since the member last opened the app. Until then, no mark doesn't mean that all is read.
    private(set) var isUpToDate = false
    /// How long the app waits before it asks again.
    var pause = Duration.seconds(60)
    
    private var isListening = false
    private var lastRequest: ContinuousClock.Instant?
    private var nextRequest: Task<Void, Never>?
    
    private var unreadOnServer = UnreadThreads()
    private var serverDate = Date.now
    /// The threads for which the server has ever counted unread replies.
    private var threadsCountedByServer: Set<String> = []
    /// Replies since the server's answer, by their event ID, because the library can report the same one again.
    private var newReplies: [String: Reply] = [:]
    /// Older replies that name the member, where the server can't know that because the room is encrypted.
    private var hiddenMentions: [String: Reply] = [:]
    /// How far the member has read in each thread.
    private var readThreads: [String: (until: Date, isPrivate: Bool)] = [:]
    private var threadsReadWhileAsking: Set<String> = []
    
    private let unreadSubject: CurrentValueSubject<UnreadThreads, Never>
    var unreadPublisher: CurrentValuePublisher<UnreadThreads, Never> {
        unreadSubject.asCurrentValuePublisher()
    }
    
    /// - Parameters:
    ///   - client: The signed-in member. Without one, as in previews, nothing asks a server.
    ///   - urlSession: The session for requests to the server.
    ///   - unread: The unread replies to start with.
    init(client: ClientProtocol?, urlSession: URLSession = .shared, unread: UnreadThreads = [:]) {
        requests = client.map { MemberRequests(client: $0, keyServiceURL: SENSConfiguration.keyServiceURL, urlSession: urlSession) }
        unreadOnServer = unread
        unreadSubject = .init(unread)
    }
    
    // MARK: - Unread replies
    
    /// The threads in a room that have unread replies.
    func unreadThreadsPublisher(roomID: String) -> AnyPublisher<Set<String>, Never> {
        unreadSubject
            .map { Set(($0[roomID] ?? [:]).keys) }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }
    
    /// Asks the server for all unread replies, at most once a minute, or every ten minutes if that's a lot of work for it.
    /// - Parameter isUrgent: Whether the member has just opened the app. Something new in a room reaches many phones at the same
    ///   moment, so otherwise each phone waits a little, not all equally long.
    func scheduleRefresh(isUrgent: Bool) {
        guard requests != nil, isUrgent || nextRequest == nil else { return }
        
        if isUrgent {
            isUpToDate = false
        }
        nextRequest?.cancel()
        let rest = lastRequest.map { pause - $0.duration(to: .now) } ?? .zero
        let delay = max(rest, isUrgent ? .zero : .seconds(Double.random(in: 5...20)))
        nextRequest = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.nextRequest = nil
            await self?.refresh()
        }
    }
    
    /// Asks the server for all unread replies now. Without an answer the marks stay as they are.
    func refresh() async {
        guard let requests else { return }
        lastRequest = .now
        
        if !isListening {
            isListening = true
            await requests.client.registerNotificationHandler(listener: ReplyListener { [weak self] reply in
                Task { @MainActor in self?.add(reply) }
            })
        }
        
        threadsReadWhileAsking = []
        do {
            let (unread, date) = try await unreadThreads(from: requests)
            let stillUnread = await reportThreadsReadOffline(in: unread)
            setServerAnswer(stillUnread.mapValues { $0.filter { !threadsReadWhileAsking.contains($0.key) } }, date: date)
            
            let isFirstAnswer = !isUpToDate
            isUpToDate = true
            publishUnread(evenIfUnchanged: isFirstAnswer)
        } catch {
            MXLog.error("[SENS] Couldn't ask for unread replies: \(error)")
        }
    }
    
    func add(_ reply: Reply) {
        // The library also reports older replies, for example when a room is opened.
        guard !isInServerAnswer(reply), reply.date > readThreads[reply.threadRootEventID]?.until ?? .distantPast else { return }
        newReplies[reply.eventID] = reply
        publishUnread()
    }
    
    /// Takes the marks off a thread that the member has read.
    /// - Parameters:
    ///   - threadRootEventID: The message that started the thread.
    ///   - roomID: The room of the thread.
    ///   - date: The time of the newest reply that the member has seen.
    ///   - isPrivate: Whether only the member may know that they have read it.
    func didRead(threadRootEventID: String, roomID: String, until date: Date, isPrivate: Bool) {
        let date = max(date, readThreads[threadRootEventID]?.until ?? date)
        readThreads[threadRootEventID] = (date, isPrivate)
        threadsReadWhileAsking.insert(threadRootEventID)
        
        unreadOnServer[roomID]?[threadRootEventID] = nil
        newReplies = newReplies.filter { $0.value.threadRootEventID != threadRootEventID || $0.value.date > date }
        hiddenMentions = hiddenMentions.filter { $0.value.threadRootEventID != threadRootEventID || $0.value.date > date }
        publishUnread()
    }
    
    /// Tells the server that the member has read all threads in a room. The library does that only for the thread that's open.
    func markAllAsRead(roomID: String, isPrivate: Bool) async {
        for threadRootEventID in (unreadSubject.value[roomID] ?? [:]).keys {
            guard let latestReply = await threadOnServer(threadRootEventID, roomID: roomID)?.latestReply,
                  await sendReadReceipt(for: latestReply.eventID, threadRootEventID: threadRootEventID, roomID: roomID, isPrivate: isPrivate) else { continue }
            didRead(threadRootEventID: threadRootEventID, roomID: roomID, until: latestReply.date, isPrivate: isPrivate)
        }
    }
    
    // MARK: - Replies
    
    /// The thread as the server knows it, or `nil` without an answer.
    func threadOnServer(_ threadRootEventID: String, roomID: String) async -> ThreadOnServer? {
        do {
            return try await requests?.thread(threadRootEventID, roomID: roomID)
        } catch {
            MXLog.error("[SENS] Couldn't ask for the thread \(threadRootEventID): \(error)")
            return nil
        }
    }
    
    // MARK: - Private
    
    private func unreadThreads(from requests: MemberRequests) async throws -> (UnreadThreads, Date) {
        if let answer = try await requests.unreadThreads() {
            pause = .seconds(60)
            return answer
        }
        
        // Before the answer, because the server may be too busy to give one.
        pause = .seconds(600)
        return try await requests.unreadThreadsFromSync()
    }
    
    /// A thread that was read while the phone was offline is still unread on the server, because the library tells it only once.
    /// - Returns: The threads that really are unread.
    private func reportThreadsReadOffline(in unread: UnreadThreads) async -> UnreadThreads {
        var unread = unread
        for (roomID, threads) in unread {
            for threadRootEventID in threads.keys {
                guard let read = readThreads[threadRootEventID],
                      let latestReply = await threadOnServer(threadRootEventID, roomID: roomID)?.latestReply,
                      latestReply.date <= read.until else { continue }
                await sendReadReceipt(for: latestReply.eventID, threadRootEventID: threadRootEventID, roomID: roomID, isPrivate: read.isPrivate)
                unread[roomID]?[threadRootEventID] = nil
            }
        }
        return unread
    }
    
    @discardableResult
    private func sendReadReceipt(for eventID: String, threadRootEventID: String, roomID: String, isPrivate: Bool) async -> Bool {
        do {
            try await requests?.sendReadReceipt(for: eventID, threadRootEventID: threadRootEventID, roomID: roomID, isPrivate: isPrivate)
            return true
        } catch {
            MXLog.error("[SENS] Couldn't mark the thread \(threadRootEventID) as read: \(error)")
            return false
        }
    }
    
    private func setServerAnswer(_ unread: UnreadThreads, date: Date) {
        unreadOnServer = unread
        serverDate = date
        threadsCountedByServer.formUnion(unread.values.flatMap(\.keys))
        
        for (eventID, reply) in newReplies where isInServerAnswer(reply) {
            newReplies[eventID] = nil
            hiddenMentions[eventID] = reply.isMention ? reply : nil
        }
        hiddenMentions = hiddenMentions.filter { _, reply in
            guard let onServer = unread[reply.roomID]?[reply.threadRootEventID] else {
                // The thread was read on another device, or the room notifies the member only about mentions.
                return !threadsCountedByServer.contains(reply.threadRootEventID)
            }
            return onServer.mentions == 0
        }
        for reply in hiddenMentions.values {
            var count = unreadOnServer[reply.roomID]?[reply.threadRootEventID] ?? .init()
            count.mentions += 1
            count.notifications = max(count.notifications, count.mentions)
            unreadOnServer[reply.roomID, default: [:]][reply.threadRootEventID] = count
        }
    }
    
    /// A reply from the very second of the answer counts as contained if its thread has a mark.
    private func isInServerAnswer(_ reply: Reply) -> Bool {
        reply.date < serverDate || (reply.date == serverDate && unreadOnServer[reply.roomID]?[reply.threadRootEventID] != nil)
    }
    
    private func publishUnread(evenIfUnchanged: Bool = false) {
        var unread = unreadOnServer
        for reply in newReplies.values {
            unread[reply.roomID, default: [:]][reply.threadRootEventID, default: .init()].notifications += 1
            unread[reply.roomID, default: [:]][reply.threadRootEventID, default: .init()].mentions += reply.isMention ? 1 : 0
        }
        unread = unread.filter { !$0.value.isEmpty }
        
        if evenIfUnchanged || unread != unreadSubject.value {
            unreadSubject.send(unread)
        }
    }
}

extension ClientProxyProtocol {
    /// All unread messages, with the replies in threads.
    var unreadCount: Int {
        let unreadReplies = threads.unreadPublisher.value.values.flatMap(\.values).map(\.notifications).reduce(0, +)
        return Int(totalUnreadNotifications) + Int(unreadReplies)
    }
}

extension RoomSummary {
    /// Makes unread replies count for their room.
    mutating func add(_ unreadThreads: [String: MemberThreads.Unread]?) {
        for unread in (unreadThreads ?? [:]).values {
            unreadNotificationsCount += unread.notifications
            unreadMentionsCount += unread.mentions
        }
    }
}

/// Picks the replies in threads out of everything that the library would notify the member about.
private final nonisolated class ReplyListener: SyncNotificationListener {
    private let onReply: @Sendable (MemberThreads.Reply) -> Void
    
    init(_ onReply: @escaping @Sendable (MemberThreads.Reply) -> Void) {
        self.onReply = onReply
    }
    
    func onNotification(notification: NotificationItem, roomId: String) {
        guard case .timeline(let event) = notification.event, let threadRootEventID = event.threadRootEventId() else { return }
        onReply(.init(eventID: event.eventId(),
                      threadRootEventID: threadRootEventID,
                      roomID: roomId,
                      date: Date(timeIntervalSince1970: TimeInterval(event.timestamp() / 1000)),
                      isMention: notification.hasMention ?? false))
    }
}
