//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import MatrixRustSDKMocks
import Testing

/// Runs against a stand-in for the homeserver.
final class MemberThreadsTests {
    private let room = "!room:example.com"
    private let settings = UserSettings.mock().account
    private let threads: MemberThreads
    
    private var unread: [String: UnreadReplies] {
        threads.unreadPublisher.value[room] ?? [:]
    }
    
    init() {
        ThreadsServer.reset()
        let client = ClientSDKMock(.init())
        threads = MemberThreads(client: client, settings: settings, urlSession: ThreadsServer.urlSession)
    }
    
    isolated deinit {
        ThreadsServer.reset()
    }
    
    @Test("The unread replies come from the server")
    func firstAnswer() async throws {
        ThreadsServer.setUnread([room: ["$one": (3, 0), "$two": (1, 1), "$read": (0, 0)], "!quiet:example.com": [:]])
        #expect(threads.unreadPublisher.value.isEmpty)
        
        await threads.refresh()
        
        #expect(threads.unreadPublisher.value == [room: ["$one": .init(notifications: 3, mentions: 0), "$two": .init(notifications: 1, mentions: 1)]])
        let request = try #require(ThreadsServer.requests.first?.url)
        #expect(ThreadsServer.requests.count == 1)
        #expect(request.path() == "/_synapse/client/eu.cusens/unread_threads")
        #expect(threads.pause == .seconds(60))
    }
    
    @Test("A server without our address is asked less often, and without taking away the keys that wait for the phone")
    func serverWithoutOurAddress() async throws {
        ThreadsServer.setUnreadInSync([room: ["$one": (3, 0), "$two": (1, 1), "$read": (0, 0)], "!quiet:example.com": [:]])
        #expect(threads.pause == .seconds(60))
        
        await threads.refresh()
        
        #expect(threads.unreadPublisher.value == [room: ["$one": .init(notifications: 3, mentions: 0), "$two": .init(notifications: 1, mentions: 1)]])
        let request = try #require(ThreadsServer.requests.last?.url)
        #expect(ThreadsServer.requests.count == 2)
        #expect(request.path() == "/_matrix/client/v3/sync")
        #expect(request.query()?.contains("since") == false)
        #expect(request.query()?.contains("unread_thread_notifications") == true)
        #expect(threads.pause == .seconds(600))
        
        // It's too busy to answer. What the app plans while it asks also waits for the longer time.
        ThreadsServer.statusCodes["/_matrix/client/v3/sync"] = 503
        ThreadsServer.onRequest = { [threads] in #expect(threads.pause == .seconds(600)) }
        await threads.refresh()
        #expect(ThreadsServer.requests.count == 4)
        #expect(threads.pause == .seconds(600))
        ThreadsServer.onRequest = nil
        
        // Now it has our address.
        ThreadsServer.setUnread([:])
        await threads.refresh()
        #expect(ThreadsServer.requests.count == 5)
        #expect(threads.unreadPublisher.value.isEmpty)
        #expect(threads.pause == .seconds(60))
    }
    
    @Test("The app asks at once when it opens, and then waits for a minute, also after it's opened again")
    func scheduleRefresh() async throws {
        ThreadsServer.setUnread([room: ["$one": (3, 0)]])
        #expect(!threads.isUpToDate)
        
        let answered = deferFulfillment(threads.unreadPublisher) { !$0.isEmpty }
        threads.scheduleRefresh(isUrgent: true)
        threads.scheduleRefresh(isUrgent: false)
        try await answered.fulfill()
        #expect(threads.isUpToDate)
        
        ThreadsServer.setUnread([:])
        let isAnsweredAgain = deferFailure(threads.unreadPublisher, timeout: .milliseconds(300)) { $0.isEmpty }
        threads.scheduleRefresh(isUrgent: true)
        try await isAnsweredAgain.fulfill()
        #expect(ThreadsServer.requests.count == 1)
        
        // The time has passed.
        threads.pause = .zero
        let isAnswered = deferFulfillment(threads.unreadPublisher) { $0.isEmpty }
        threads.scheduleRefresh(isUrgent: true)
        try await isAnswered.fulfill()
        #expect(ThreadsServer.requests.count == 2)
    }
    
    @Test("A reply counts once on top of the server's answer, and an older one doesn't")
    func newReplies() async {
        ThreadsServer.setUnread([room: ["$one": (3, 0)]])
        await threads.refresh()
        
        threads.add(makeReply("$old", in: "$one", at: -60))
        threads.add(makeReply("$sameSecond", in: "$one", at: 0))
        #expect(unread == ["$one": .init(notifications: 3, mentions: 0)])
        
        threads.add(makeReply("$new", in: "$one", at: 60))
        threads.add(makeReply("$new", in: "$one", at: 60))
        threads.add(makeReply("$mention", in: "$two", at: 61, isMention: true))
        #expect(unread == ["$one": .init(notifications: 4, mentions: 0), "$two": .init(notifications: 1, mentions: 1)])
        
        // The next answer contains them.
        ThreadsServer.setUnread([room: ["$one": (4, 0), "$two": (1, 1)]], at: 120)
        await threads.refresh()
        #expect(unread == ["$one": .init(notifications: 4, mentions: 0), "$two": .init(notifications: 1, mentions: 1)])
    }
    
    @Test("A thread that was read has no marks until the next new reply")
    func readThread() async {
        ThreadsServer.setUnread([room: ["$one": (3, 1), "$two": (1, 0)]])
        await threads.refresh()
        threads.add(makeReply("$new", in: "$one", at: 60))
        #expect(unread["$one"]?.notifications == 4)
        
        threads.didRead(threadRootEventID: "$one", roomID: room, until: ThreadsServer.start.addingTimeInterval(60), isPrivate: false)
        #expect(unread == ["$two": .init(notifications: 1, mentions: 0)])
        
        // The library reports replies again when the room is opened.
        threads.add(makeReply("$new", in: "$one", at: 60))
        #expect(unread["$one"] == nil)
        
        threads.add(makeReply("$newer", in: "$one", at: 61))
        #expect(unread["$one"] == .init(notifications: 1, mentions: 0))
    }
    
    @Test("A reply that arrives after the member has read the others keeps its mark")
    func readOlderReplies() async {
        ThreadsServer.setUnread([room: ["$one": (3, 0)]])
        await threads.refresh()
        threads.add(makeReply("$new", in: "$one", at: 60))
        threads.add(makeReply("$newer", in: "$one", at: 61, isMention: true))
        
        threads.didRead(threadRootEventID: "$one", roomID: room, until: ThreadsServer.start.addingTimeInterval(60), isPrivate: false)
        #expect(unread == ["$one": .init(notifications: 1, mentions: 1)])
    }
    
    // MARK: - The number beside a room
    
    @Test("Replies count for their room until the member opens it, also after a restart, and their thread keeps its mark")
    func openRoom() async {
        ThreadsServer.setUnread([room: ["$one": (3, 1), "$two": (1, 0)], "!other:example.com": ["$other": (2, 0)]])
        await threads.refresh()
        #expect(threads.unseenReplies(roomID: room) == .init(notifications: 4, mentions: 1))
        
        threads.didOpen(roomID: room)
        #expect(threads.unseenReplies(roomID: room) == .init())
        #expect(threads.unseenReplies(roomID: "!other:example.com") == .init(notifications: 2, mentions: 0))
        #expect(unread == ["$one": .init(notifications: 3, mentions: 1), "$two": .init(notifications: 1, mentions: 0)])
        
        let afterRestart = makeThreadsAfterRestart()
        await afterRestart.refresh()
        #expect(afterRestart.unreadPublisher.value[room]?.count == 2)
        #expect(afterRestart.unseenReplies(roomID: room) == .init())
        #expect(afterRestart.unseenReplies(roomID: "!other:example.com") == .init(notifications: 2, mentions: 0))
    }
    
    @Test("A reply after the member has opened the room counts until they leave it, and only that one")
    func replyInOpenRoom() async {
        ThreadsServer.setUnread([room: ["$one": (3, 0)]])
        await threads.refresh()
        threads.didOpen(roomID: room)
        
        threads.add(makeReply("$new", in: "$one", at: 20, isMention: true))
        #expect(threads.unseenReplies(roomID: room) == .init(notifications: 1, mentions: 1))
        
        for seconds in [30.0, 90] {
            ThreadsServer.setUnread([room: ["$one": (4, 1)]], at: seconds)
            await threads.refresh()
            #expect(threads.unseenReplies(roomID: room) == .init(notifications: 1, mentions: 1))
        }
        
        threads.didLeave(roomID: room)
        #expect(threads.unseenReplies(roomID: room) == .init())
        await threads.refresh()
        #expect(threads.unseenReplies(roomID: room) == .init())
    }
    
    @Test("A reply that the library doesn't report counts from the server's next answer, one that it reports twice counts once")
    func unreportedReply() async {
        ThreadsServer.setUnread([room: ["$one": (3, 0)]])
        await threads.refresh()
        threads.add(makeReply("$seen", in: "$one", at: 10))
        threads.didOpen(roomID: room)
        threads.add(makeReply("$seen", in: "$one", at: 10))
        threads.add(makeReply("$new", in: "$one", at: 20))
        #expect(threads.unseenReplies(roomID: room).notifications == 1)
        
        ThreadsServer.setUnread([room: ["$one": (5, 0)]], at: 30)
        await threads.refresh()
        #expect(threads.unseenReplies(roomID: room).notifications == 1)
        
        ThreadsServer.setUnread([room: ["$one": (6, 0)]], at: 90)
        await threads.refresh()
        #expect(threads.unseenReplies(roomID: room).notifications == 2)
    }
    
    @Test("Replies don't count in a room that the member opened before the server's first answer, except those since then")
    func openRoomBeforeAnswer() async {
        threads.didOpen(roomID: room)
        threads.add(makeReply("$new", in: "$one", at: secondsUntilNow + 60))
        
        ThreadsServer.setUnread([room: ["$one": (4, 0)]], at: secondsUntilNow + 120)
        await threads.refresh()
        #expect(unread["$one"]?.notifications == 4)
        #expect(threads.unseenReplies(roomID: room).notifications == 1)
    }
    
    @Test("Replies count in a room that the member hasn't opened since they last opened the app")
    func openApp() async throws {
        threads.didOpen(roomID: room)
        
        ThreadsServer.setUnread([room: ["$one": (3, 0)]])
        let answered = deferFulfillment(threads.unreadPublisher) { !$0.isEmpty }
        threads.scheduleRefresh(isUrgent: true)
        // The room was still open. The member leaves it, for example for the room of a notification.
        threads.didLeave(roomID: room)
        try await answered.fulfill()
        #expect(threads.unseenReplies(roomID: room).notifications == 3)
    }
    
    @Test("New replies count after the member has read the thread, here or on another device, no matter how many there were before",
          arguments: [true, false], [2, 3, 4])
    func replyAfterReading(isReadHere: Bool, numberOfReplies: Int) async {
        ThreadsServer.setUnread([room: ["$one": (3, 0)]])
        await threads.refresh()
        threads.didOpen(roomID: room)
        #expect(threads.unseenReplies(roomID: room) == .init())
        
        if isReadHere {
            threads.didRead(threadRootEventID: "$one", roomID: room, until: time(10), isPrivate: false)
        }
        for number in 1...numberOfReplies {
            threads.add(makeReply("$new\(number)", in: "$one", at: 20))
        }
        #expect(threads.unseenReplies(roomID: room).notifications == UInt(numberOfReplies))
        
        ThreadsServer.setUnread([room: ["$one": (numberOfReplies, 0)]], at: 60)
        await threads.refresh()
        #expect(threads.unseenReplies(roomID: room).notifications == UInt(numberOfReplies))
    }
    
    @Test("New replies count after the member has read the thread on another device while the app was closed")
    func replyWhileClosed() async {
        ThreadsServer.setUnread([room: ["$one": (3, 0)]])
        await threads.refresh()
        threads.didOpen(roomID: room)
        #expect(threads.unseenReplies(roomID: room) == .init())
        
        let afterRestart = makeThreadsAfterRestart()
        ThreadsServer.setUnread([room: ["$one": (2, 0)]], at: 60)
        await afterRestart.refresh()
        #expect(afterRestart.unseenReplies(roomID: room).notifications == 2)
    }
    
    @Test("A new mention counts as one after a restart, although the server doesn't know about the older one")
    func mentionAfterRestart() async {
        ThreadsServer.setUnread([:])
        await threads.refresh()
        threads.add(makeReply("$hidden", in: "$one", at: 10, isMention: true))
        threads.didOpen(roomID: room)
        #expect(threads.unseenReplies(roomID: room) == .init())
        
        let afterRestart = makeThreadsAfterRestart()
        ThreadsServer.setUnread([room: ["$one": (1, 0)]], at: 20)
        await afterRestart.refresh()
        #expect(afterRestart.unseenReplies(roomID: room) == .init())
        
        afterRestart.add(makeReply("$new", in: "$one", at: 30, isMention: true))
        #expect(afterRestart.unseenReplies(roomID: room) == .init(notifications: 1, mentions: 1))
    }
    
    @Test("Nothing is remembered about a member who signs out while a room is open")
    func signOut() async {
        ThreadsServer.setUnread([room: ["$one": (3, 0)]])
        await threads.refresh()
        
        threads.forgetSettings()
        threads.didLeave(roomID: room)
        #expect(threads.unseenReplies(roomID: room) == .init())
        #expect(settings.seenRepliesByRoomID.isEmpty)
    }
    
    // MARK: - Reading threads
    
    @Test("The server hears again about a thread that the member read while the phone was offline")
    func readOffline() async {
        ThreadsServer.setUnread([room: ["$one": (3, 0), "$two": (1, 0)]])
        ThreadsServer.setThread("$one", in: room, count: 3, content: ["body": "Salut"])
        ThreadsServer.setThread("$two", in: room, count: 1, content: ["body": "Salut"])
        ThreadsServer.answers["/_matrix/client/v3/rooms/\(room)/receipt/m.read.private/$latest"] = [String: String]()
        threads.didRead(threadRootEventID: "$one", roomID: room, until: ThreadsServer.start, isPrivate: true)
        threads.didRead(threadRootEventID: "$two", roomID: room, until: ThreadsServer.start.addingTimeInterval(-1), isPrivate: true)
        
        await threads.refresh()
        
        #expect(unread == ["$two": .init(notifications: 1, mentions: 0)])
        let receipts = ThreadsServer.requests.filter { $0.method == "POST" }
        #expect(receipts.map(\.body) == [["thread_id": "$one"]])
    }
    
    @Test("A mention stays when the server can't see it, because the room is encrypted")
    func hiddenMention() async {
        ThreadsServer.setUnread([:])
        await threads.refresh()
        threads.add(makeReply("$counted", in: "$one", at: 60, isMention: true))
        threads.add(makeReply("$onlyMentions", in: "$two", at: 60, isMention: true))
        
        for seconds in [120.0, 180] {
            ThreadsServer.setUnread([room: ["$one": (3, 0)]], at: seconds)
            await threads.refresh()
            #expect(unread == ["$one": .init(notifications: 3, mentions: 1), "$two": .init(notifications: 1, mentions: 1)])
        }
        
        // The first one was read on another device.
        ThreadsServer.setUnread([:], at: 240)
        await threads.refresh()
        #expect(unread == ["$two": .init(notifications: 1, mentions: 1)])
        
        threads.didRead(threadRootEventID: "$two", roomID: room, until: ThreadsServer.start.addingTimeInterval(60), isPrivate: false)
        #expect(unread.isEmpty)
    }
    
    @Test("A thread that the member reads while the server answers doesn't get its marks back")
    func readWhileAsking() async {
        ThreadsServer.setUnread([room: ["$one": (3, 0), "$two": (1, 0)]])
        ThreadsServer.onRequest = { [threads, room] in
            threads.didRead(threadRootEventID: "$one", roomID: room, until: ThreadsServer.start, isPrivate: false)
        }
        
        await threads.refresh()
        #expect(unread == ["$two": .init(notifications: 1, mentions: 0)])
    }
    
    @Test("The marks stay when our server restarts or is too busy, and it isn't asked for more work", arguments: [404, 500, 502])
    func serverTrouble(statusCode: Int) async {
        ThreadsServer.setUnread([room: ["$one": (3, 0)]])
        await threads.refresh()
        #expect(unread["$one"]?.notifications == 3)
        
        ThreadsServer.statusCodes["/_synapse/client/eu.cusens/unread_threads"] = statusCode
        await threads.refresh()
        #expect(unread["$one"]?.notifications == 3)
        #expect(ThreadsServer.requests.count == 2)
        #expect(threads.pause == .seconds(60))
    }
    
    @Test("Marking a room as read tells the server about the newest reply of each unread thread", arguments: [true, false])
    func markAllAsRead(isPrivate: Bool) async throws {
        let receiptType = isPrivate ? "m.read.private" : "m.read"
        ThreadsServer.setUnread([room: ["$one": (3, 0)], "!other:example.com": ["$other": (1, 0)]])
        ThreadsServer.setThread("$one", in: room, count: 3, content: ["body": "Salut"])
        ThreadsServer.answers["/_matrix/client/v3/rooms/\(room)/receipt/\(receiptType)/$latest"] = [String: String]()
        await threads.refresh()
        
        await threads.markAllAsRead(roomID: room, isPrivate: isPrivate)
        
        #expect(threads.unreadPublisher.value == ["!other:example.com": ["$other": .init(notifications: 1, mentions: 0)]])
        let receipt = try #require(ThreadsServer.requests.last)
        #expect(receipt.method == "POST")
        #expect(receipt.url.path(percentEncoded: false).hasSuffix("/receipt/\(receiptType)/$latest"))
        #expect(receipt.body == ["thread_id": "$one"])
    }
    
    @Test("The server's number of replies and its newest reply, with its last change, also when it can't be read")
    func threadOnServer() async {
        ThreadsServer.setThread("$one", in: room, count: 41, content: ["body": "Salut"])
        ThreadsServer.setThread("$edited", in: room, count: 2, content: ["body": "Salut"], newContent: ["body": "Bună"])
        ThreadsServer.setThread("$encrypted", in: room, count: 2, type: "m.room.encrypted", content: ["ciphertext": "…"])
        ThreadsServer.setThread("$odd", in: room, count: 2, type: "com.example.odd", content: ["body": 5])
        ThreadsServer.setThread("$notMessage", in: room, count: 2, type: "com.example.odd", content: ["body": "Salut"])
        ThreadsServer.answers["/_matrix/client/v3/rooms/\(room)/event/$alone"] = ["event_id": "$alone"]
        
        let thread = await threads.threadOnServer("$one", roomID: room)
        #expect(thread == .init(numberOfReplies: 41,
                                latestReply: .init(eventID: "$latest", senderID: "@ana:example.com", date: ThreadsServer.start, body: "Salut")))
        #expect(await threads.threadOnServer("$edited", roomID: room)?.latestReply.body == "Bună")
        for unreadable in ["$encrypted", "$odd", "$notMessage"] {
            let thread = await threads.threadOnServer(unreadable, roomID: room)
            #expect(thread?.numberOfReplies == 2)
            #expect(thread?.latestReply.body == nil)
        }
        #expect(await threads.threadOnServer("$alone", roomID: room) == nil)
        #expect(await threads.threadOnServer("$unknown", roomID: room) == nil)
    }
    
    @Test("A slash in an older ID stays inside the ID")
    func slashInID() async {
        _ = await threads.threadOnServer("$a/b", roomID: room)
        #expect(ThreadsServer.requests.first?.url.path().hasSuffix("/event/$a%2Fb") == true)
    }
    
    // MARK: - All threads of a room
    
    @Test("Threads load until one has no replies since the oldest message, and go on from there")
    func roomThreads() async {
        let roomThreads = RoomThreads(roomID: room, threads: threads)
        ThreadsServer.setThreads(["$one": 100, "$two": 50], in: room, nextPage: "2")
        #expect(await roomThreads.load(since: ThreadsServer.start.addingTimeInterval(60)).keys.sorted() == ["$one", "$two"])
        #expect(await roomThreads.load(since: ThreadsServer.start.addingTimeInterval(55)).isEmpty)
        #expect(ThreadsServer.requests.count == 1)
        
        ThreadsServer.setThreads(["$three": 40], in: room, nextPage: nil)
        let older = await roomThreads.load(since: ThreadsServer.start.addingTimeInterval(45))
        #expect(older["$three"]?.numberOfReplies == 5)
        #expect(older.count == 1)
        #expect(ThreadsServer.requests.last?.url.query()?.contains("from=2") == true)
        
        // There are no more.
        #expect(await roomThreads.load(since: .distantPast).isEmpty)
        #expect(ThreadsServer.requests.count == 2)
    }
    
    @Test("Threads load again after the server didn't answer")
    func roomThreadsTrouble() async {
        let roomThreads = RoomThreads(roomID: room, threads: threads)
        #expect(await roomThreads.load(since: ThreadsServer.start).isEmpty)
        
        ThreadsServer.setThreads(["$one": 100], in: room, nextPage: nil)
        #expect(await roomThreads.load(since: ThreadsServer.start).keys.sorted() == ["$one"])
    }
    
    // MARK: - Helpers
    
    /// For replies that arrive before the server's first answer. Until then the phone's clock counts.
    private var secondsUntilNow: TimeInterval {
        max(Date.now.timeIntervalSince(ThreadsServer.start), 0)
    }
    
    private func makeThreadsAfterRestart() -> MemberThreads {
        MemberThreads(client: ClientSDKMock(.init()), settings: settings, urlSession: ThreadsServer.urlSession)
    }
    
    private func time(_ seconds: TimeInterval) -> Date {
        ThreadsServer.start.addingTimeInterval(seconds)
    }
    
    private func makeReply(_ eventID: String, in thread: String, at seconds: TimeInterval, isMention: Bool = false) -> MemberThreads.Reply {
        .init(eventID: eventID, threadRootEventID: thread, roomID: room, date: time(seconds), isMention: isMention)
    }
}

// MARK: - The stand-in

final nonisolated class ThreadsServer: URLProtocol {
    struct Request {
        let method: String
        let url: URL
        let body: [String: String]?
    }
    
    /// 24 December 2026, 09:00 UTC, the time of the server's first answer.
    static let start = Date(timeIntervalSince1970: 1_798_102_800)
    
    /// The answers by path. Any other path is unknown.
    nonisolated(unsafe) static var answers: [String: any Sendable] = [:]
    /// The status by path, if it isn't the usual one.
    nonisolated(unsafe) static var statusCodes: [String: Int] = [:]
    nonisolated(unsafe) static var requests: [Request] = []
    nonisolated(unsafe) static var date = start
    nonisolated(unsafe) static var onRequest: (@MainActor () -> Void)?
    
    static var urlSession: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ThreadsServer.self]
        return URLSession(configuration: configuration)
    }
    
    static func reset() {
        (answers, statusCodes, requests, date, onRequest) = ([:], [:], [], start, nil)
    }
    
    static func setUnread(_ rooms: [String: [String: (Int, Int)]], at seconds: TimeInterval = 0) {
        date = start.addingTimeInterval(seconds)
        answers["/_synapse/client/eu.cusens/unread_threads"] = ["rooms": makeCounts(rooms)] as [String: any Sendable]
        statusCodes = [:]
    }
    
    /// Makes it a server without our own address.
    static func setUnreadInSync(_ rooms: [String: [String: (Int, Int)]]) {
        let rooms = makeCounts(rooms).mapValues { ["unread_thread_notifications": $0] }
        answers["/_matrix/client/v3/sync"] = ["next_batch": "s1", "rooms": ["join": rooms]] as [String: any Sendable]
        answers["/_synapse/client/eu.cusens/unread_threads"] = ["errcode": "M_UNRECOGNIZED", "error": "Unrecognized request"]
        statusCodes["/_synapse/client/eu.cusens/unread_threads"] = 404
    }
    
    static func setThread(_ eventID: String, in room: String, count: Int, type: String = "m.room.message",
                          content: [String: any Sendable], newContent: [String: String]? = nil) {
        var latestReply = makeLatestReply(type: type, content: content)
        if let newContent {
            latestReply["unsigned"] = ["m.relations": ["m.replace": ["content": ["m.new_content": newContent]]]]
        }
        answers["/_matrix/client/v3/rooms/\(room)/event/\(eventID)"] = makeThreadRoot(eventID, count: count, latestReply: latestReply)
    }
    
    /// - Parameters:
    ///   - threads: When the newest reply of each thread was sent, in seconds after `start`.
    ///   - room: The room that the threads are in.
    ///   - nextPage: What to ask for to get more threads.
    static func setThreads(_ threads: [String: Int], in room: String, nextPage: String?) {
        let roots = threads.map { eventID, seconds in
            makeThreadRoot(eventID, count: 5, latestReply: makeLatestReply(at: seconds, content: ["body": "Salut"]))
        }
        var answer: [String: any Sendable] = ["chunk": roots]
        answer["next_batch"] = nextPage
        answers["/_matrix/client/v1/rooms/\(room)/threads"] = answer
    }
    
    private static func makeCounts(_ rooms: [String: [String: (Int, Int)]]) -> [String: [String: [String: Int]]] {
        rooms.mapValues { $0.mapValues { ["notification_count": $0.0, "highlight_count": $0.1] } }
    }
    
    private static func makeThreadRoot(_ eventID: String, count: Int, latestReply: [String: any Sendable]) -> [String: any Sendable] {
        let thread: [String: any Sendable] = ["count": count, "current_user_participated": true, "latest_event": latestReply]
        return ["event_id": eventID, "unsigned": ["m.relations": ["m.thread": thread]]]
    }
    
    private static func makeLatestReply(at seconds: Int = 0, type: String = "m.room.message", content: [String: any Sendable]) -> [String: any Sendable] {
        ["event_id": "$latest", "sender": "@ana:example.com", "type": type,
         "origin_server_ts": (Int(start.timeIntervalSince1970) + seconds) * 1000 + 400, "content": content]
    }
    
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { }
    
    override func startLoading() {
        guard let url = request.url, let method = request.httpMethod else { return }
        Self.requests.append(.init(method: method, url: url, body: request.bodyData.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }))
        if let onRequest = Self.onRequest {
            DispatchQueue.main.sync { MainActor.assumeIsolated { onRequest() } }
        }
        
        let answer = Self.answers[url.path(percentEncoded: false)]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        // swiftlint:disable:next force_unwrapping
        let response = HTTPURLResponse(url: url, statusCode: Self.statusCodes[url.path(percentEncoded: false)] ?? (answer == nil ? 404 : 200), httpVersion: nil, headerFields: ["Date": formatter.string(from: Self.date)])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if let answer, let data = try? JSONSerialization.data(withJSONObject: answer) { client?.urlProtocol(self, didLoad: data) }
        client?.urlProtocolDidFinishLoading(self)
    }
}

nonisolated extension URLRequest {
    /// `URLSession` hands the body over as a stream.
    var bodyData: Data? {
        guard let httpBodyStream else { return httpBody }
        httpBodyStream.open()
        defer { httpBodyStream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while case let count = httpBodyStream.read(&buffer, maxLength: buffer.count), count > 0 {
            data.append(contentsOf: buffer[..<count])
        }
        return data
    }
}
