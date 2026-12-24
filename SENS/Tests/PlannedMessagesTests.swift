//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing

final class PlannedMessagesTests {
    private let room = "!room/one:example.com"
    private let powerLevels = RoomPowerLevelsSDKMock()
    private let roomMock: RoomSDKMock
    private let client = ClientSDKMock(.init(userID: "@ana:example.com"))
    private let file = PlannedMessagesFile(userID: "@\(UUID().uuidString):example.com", folder: .temporaryDirectory)
    private let planned: PlannedMessages
    
    private var bodies: [String?] {
        planned.messages.map(\.content?.body)
    }
    
    init() {
        PlanningServer.reset()
        roomMock = RoomSDKMock(id: room, powerLevels: powerLevels)
        client.getRoomRoomIdReturnValue = roomMock
        client.deviceIdReturnValue = PlanningServer.deviceID
        planned = PlannedMessages(client: client, file: file, urlSession: PlanningServer.urlSession)
    }
    
    isolated deinit {
        PlanningServer.reset()
        file.delete()
    }
    
    // MARK: - Planning
    
    @Test("A planned message is on the server's list, and so on the member's other devices")
    func plan() async throws {
        #expect(planned.messages.isEmpty)
        let content = PlannedMessage.Content(body: "Bună dimineața", mentions: .init(room: true))
        let date = Date.now.addingTimeInterval(8 * 60 * 60).roundedToMinute
        
        try await planned.plan(content, roomID: room, date: date)
        
        #expect(planned.messages.map(\.content) == [content])
        #expect(planned.messages.map(\.date) == [date])
        let request = try #require(PlanningServer.requests.last { $0.method == "PUT" })
        #expect(request.body as NSDictionary == ["msgtype": "m.text", "body": "Bună dimineața", "m.mentions": ["room": true]])
        
        let otherDevice = PlannedMessages(client: client, urlSession: PlanningServer.urlSession)
        await otherDevice.load()
        #expect(otherDevice.messages == planned.messages)
        #expect(otherDevice.longestDelay == 86400)
    }
    
    @Test("In an encrypted room this phone knows the text, and the member's other devices only that there is a message")
    func planEncrypted() async throws {
        roomMock.latestEncryptionStateReturnValue = .encrypted
        let message = try await plan("Salut", in: 60)
        await planned.load()
        #expect(planned.messages == [message])
        #expect(bodies == ["Salut"])
        
        let otherClient = ClientSDKMock(.init())
        otherClient.deviceIdReturnValue = "OTHER"
        let otherDevice = PlannedMessages(client: otherClient, urlSession: PlanningServer.urlSession)
        await otherDevice.load()
        #expect(otherDevice.messages == [.init(id: message.id, roomID: room, date: message.date, isFromOtherDevice: true)])
        
        let afterRestart = PlannedMessages(client: client, file: file, urlSession: PlanningServer.urlSession)
        try await afterRestart.replace(afterRestart.messages[0], content: .init(body: "Bună"))
        #expect(afterRestart.messages.map(\.content?.body) == ["Bună"])
        
        await otherDevice.load()
        try await otherDevice.cancel(otherDevice.messages[0])
        #expect(PlanningServer.planned.isEmpty)
    }
    
    @Test("Writing in an encrypted room needs the right to send encrypted messages", arguments: [true, false])
    func planEncryptedRight(isAllowed: Bool) async {
        roomMock.latestEncryptionStateReturnValue = .encrypted
        powerLevels.canOwnUserSendMessageMessageClosure = { $0 == .roomEncrypted ? isAllowed : !isAllowed }
        _ = try? await plan("Salut", in: 60)
        #expect(planned.messages.count == (isAllowed ? 1 : 0))
    }
    
    @Test("Nothing is planned where the member may not write, or for a time that has passed")
    func planRefused() async {
        powerLevels.canOwnUserSendMessageMessageReturnValue = false
        await #expect(throws: PlannedMessages.Failure.mayNotWrite) { try await self.plan("Salut", in: 60) }
        powerLevels.canOwnUserSendMessageMessageReturnValue = true
        
        roomMock.membershipReturnValue = .left
        await #expect(throws: PlannedMessages.Failure.mayNotWrite) { try await self.plan("Salut", in: 60) }
        roomMock.membershipReturnValue = .joined
        
        await #expect(throws: PlannedMessages.Failure.timeHasPassed) { try await self.plan("Salut", in: -1) }
        #expect(PlanningServer.requests.isEmpty)
    }
    
    @Test("A message counts as planned when only the server's answer got lost", arguments: [EncryptionState.notEncrypted, .encrypted])
    func planWithoutAnswer(encryption: EncryptionState) async throws {
        roomMock.latestEncryptionStateReturnValue = encryption
        try await plan("Salut", in: 60)
        PlanningServer.losesNextAnswerTo = "PUT"
        
        try await plan("Salut", in: 120)
        #expect(planned.messages.count == 2)
        
        PlanningServer.isDown = true
        await #expect(throws: (any Error).self) { try await self.plan("Bună", in: 180) }
        #expect(bodies == ["Salut", "Salut"])
    }
    
    @Test("Another try after the connection was lost doesn't plan the message twice", arguments: [EncryptionState.notEncrypted, .encrypted])
    func planAgainWithoutAnswer(encryption: EncryptionState) async throws {
        roomMock.latestEncryptionStateReturnValue = encryption
        let date = Date.now.addingTimeInterval(3600).roundedToMinute
        PlanningServer.losesNextAnswerTo = "PUT"
        PlanningServer.isDownAfterLoss = true
        await #expect(throws: (any Error).self) { try await self.planned.plan(.init(body: "Salut"), roomID: self.room, date: date) }
        #expect(planned.messages.isEmpty)
        
        // Still no connection.
        await #expect(throws: PlannedMessages.Failure.noConnection) { try await self.planned.plan(.init(body: "Salut"), roomID: self.room, date: date) }
        
        PlanningServer.isDown = false
        await planned.load()
        try await planned.plan(.init(body: "Salut"), roomID: room, date: date)
        #expect(bodies == ["Salut"])
        #expect(PlanningServer.planned.count == 1)
        
        // The same text on purpose, later.
        try await planned.plan(.init(body: "Salut"), roomID: room, date: date)
        #expect(bodies == ["Salut", "Salut"])
        #expect(PlanningServer.planned.count == 2)
    }
    
    @Test("The text stays when the list loads before the server's answer comes")
    func planWhileLoading() async throws {
        roomMock.latestEncryptionStateReturnValue = .encrypted
        PlanningServer.onPlan = { [planned] in await planned.load() }
        try await plan("Salut", in: 60)
        await planned.load()
        #expect(bodies == ["Salut"])
    }
    
    @Test("A message that another device planned for the same minute isn't taken for one that failed")
    func planAtTheSameTime() async {
        roomMock.latestEncryptionStateReturnValue = .encrypted
        PlanningServer.addEncrypted(in: room, delay: PlannedMessage.delay(until: (.now + 3600).roundedToMinute), deviceID: "OTHER")
        PlanningServer.refusal = .Generic(msg: "Can't encrypt", details: nil)
        await #expect(throws: PlannedMessages.Failure.notPlanned) { try await self.plan("Salut", in: 60) }
        #expect(bodies == [nil])
    }
    
    @Test("A message that failed isn't taken for an earlier one with the same text and time")
    func planSameAgain() async throws {
        try await plan("Salut", in: 60)
        PlanningServer.refusal = .Generic(msg: "No", details: nil)
        await #expect(throws: PlannedMessages.Failure.notPlanned) { try await self.plan("Salut", in: 60) }
        #expect(bodies == ["Salut"])
    }
    
    @Test("People who join later may not be able to read a message in an encrypted room, unless it's a private chat", arguments: [
        (EncryptionState.encrypted, true, UInt64(2), false),
        (.encrypted, true, 3, true),
        (.encrypted, false, 2, true),
        (.notEncrypted, false, 20, false)
    ])
    func encryptedGroup(encryption: EncryptionState, isDirect: Bool, members: UInt64, expected: Bool) async {
        roomMock.encryptionStateReturnValue = encryption
        roomMock.isDirectReturnValue = isDirect
        roomMock.activeMembersCountReturnValue = members
        #expect(await planned.isEncryptedGroup(room) == expected)
    }
    
    @Test("The events that calls plan don't show as messages", arguments: [18000, 3_600_000])
    func calls(delay: Int) async {
        PlanningServer.add("Salut", in: room, minutes: 60)
        PlanningServer.addCall(in: room)
        PlanningServer.addEncrypted(in: room, delay: delay)
        await planned.load()
        #expect(bodies == ["Salut"])
    }
    
    @Test("A server that doesn't send later is only asked whether it does", arguments: [nil, 0])
    func unsupported(longestDelay: Int?) async {
        PlanningServer.longestDelay = longestDelay
        await planned.load()
        #expect(planned.longestDelay == nil)
        #expect(PlanningServer.requests.map(\.path) == ["/_matrix/client/v3/capabilities"])
    }
    
    @Test("The list says when it couldn't be loaded, and keeps what the phone knows")
    func loadOffline() async throws {
        #expect(planned.loadState == .loading)
        try await plan("Salut", in: 60)
        await planned.load()
        #expect(planned.loadState == .loaded)
        
        PlanningServer.isDown = true
        await planned.load()
        #expect(planned.loadState == .failed)
        #expect(bodies == ["Salut"])
    }
    
    // MARK: - Changing
    
    @Test("A changed message takes the place of the old one, and never leaves a gap")
    func replace() async throws {
        let old = try await plan("Salut", in: 60)
        try await planned.replace(old, content: .init(body: "Bună"))
        
        #expect(bodies == ["Bună"])
        #expect(planned.messages.map(\.date) == [old.date])
        #expect(PlanningServer.bodies == ["Bună"])
        #expect(PlanningServer.requests.suffix(2).map(\.method) == ["PUT", "POST"])
        
        let date = old.date.addingTimeInterval(60 * 60)
        try await planned.replace(planned.messages[0], date: date)
        #expect(bodies == ["Bună"])
        #expect(planned.messages.map(\.date) == [date])
    }
    
    @Test("The old message stays when the change doesn't reach the server")
    func replaceOffline() async throws {
        let old = try await plan("Salut", in: 60)
        PlanningServer.isDown = true
        await #expect(throws: (any Error).self) { try await self.planned.replace(old, content: .init(body: "Bună")) }
        #expect(planned.messages == [old])
    }
    
    @Test("Only one message is left when just the server's answer about the old one got lost")
    func replaceWithoutAnswer() async throws {
        let old = try await plan("Salut", in: 60)
        PlanningServer.losesNextAnswerTo = "POST"
        try await planned.replace(old, content: .init(body: "Bună"))
        #expect(bodies == ["Bună"])
        #expect(PlanningServer.bodies == ["Bună"])
    }
    
    @Test("The new message goes when the server keeps the old one")
    func replaceRefused() async throws {
        let old = try await plan("Salut", in: 60)
        PlanningServer.failsToCancel = old.id
        await #expect(throws: MemberRequests.Failure.self) { try await self.planned.replace(old, content: .init(body: "Bună")) }
        #expect(bodies == ["Salut"])
        #expect(PlanningServer.bodies == ["Salut"])
    }
    
    @Test("Both messages show when the connection is lost in the middle of a change")
    func replaceHalfway() async throws {
        let old = try await plan("Salut", in: 60)
        PlanningServer.losesNextAnswerTo = "POST"
        PlanningServer.isDownAfterLoss = true
        await #expect(throws: PlannedMessages.Failure.oldOneMayRemain) { try await self.planned.replace(old, date: old.date + 3600) }
        #expect(planned.messages.map(\.date) == [old.date, old.date + 3600])
        
        PlanningServer.isDown = false
        await planned.load()
        #expect(planned.messages.map(\.date) == [old.date + 3600])
    }
    
    @Test("A message that another device has cancelled doesn't come back with a change")
    func replaceCancelled() async throws {
        let old = try await plan("Salut", in: 60)
        PlanningServer.planned = []
        await #expect(throws: PlannedMessages.Failure.noLongerPlanned) { try await self.planned.replace(old, content: .init(body: "Bună")) }
        #expect(planned.messages.isEmpty)
        #expect(PlanningServer.bodies.isEmpty)
    }
    
    @Test("A new text comes too late once the message's time has passed")
    func replaceTextTooLate() async throws {
        let planned = remember("Salut", minutes: -1)
        let old = try #require(file.read().first)
        await #expect(throws: PlannedMessages.Failure.noLongerPlanned) { try await planned.replace(old, content: .init(body: "Bună")) }
        #expect(!PlanningServer.requests.contains { $0.method == "PUT" })
    }
    
    @Test("A message that arrives while the member changes it doesn't arrive twice")
    func replaceTooLate() async throws {
        let planned = remember("Salut", minutes: 0)
        let old = try #require(file.read().first)
        PlanningServer.arrived = ["Salut"]
        await #expect(throws: PlannedMessages.Failure.noLongerPlanned) { try await planned.replace(old, date: .now + 3600) }
        #expect(PlanningServer.bodies.isEmpty)
        #expect(planned.messages.isEmpty)
    }
    
    // MARK: - Cancelling
    
    @Test("A cancelled message is gone here and on the server")
    func cancel() async throws {
        let message = try await plan("Salut", in: 60)
        #expect(PlanningServer.bodies == ["Salut"])
        
        try await planned.cancel(message)
        #expect(planned.messages.isEmpty)
        #expect(PlanningServer.bodies.isEmpty)
        #expect(file.read().isEmpty)
    }
    
    @Test("Cancelling a message that another device has cancelled is fine")
    func cancelTwice() async throws {
        let message = try await plan("Salut", in: 60)
        PlanningServer.planned = []
        try await planned.cancel(message)
        #expect(planned.messages.isEmpty)
    }
    
    @Test("A message stays in the list when the server can't be reached to cancel it")
    func cancelOffline() async throws {
        let message = try await plan("Salut", in: 60)
        PlanningServer.isDown = true
        await #expect(throws: (any Error).self) { try await self.planned.cancel(message) }
        #expect(planned.messages == [message])
    }
    
    @Test("Nothing stays on the phone after signing out")
    func signOut() throws {
        let userID = "@\(UUID().uuidString):example.com"
        let file = PlannedMessagesFile(userID: userID)
        try file.write([.init(id: "planned", roomID: room, date: .now, content: .init(body: "Salut"))])
        #expect(file.read().count == 1)
        UserSettings.mock(userID: userID).account.reset()
        #expect(file.read().isEmpty)
    }
    
    // MARK: - After the time has passed
    
    @Test("A message that arrived leaves the list", arguments: ["m.room.message", "m.room.encrypted"])
    func arrived(type: String) async {
        let planned = remember("Salut", minutes: -10)
        PlanningServer.arrivedType = type
        PlanningServer.arrived = ["Salut"]
        await planned.load()
        #expect(planned.messages.isEmpty)
        #expect(file.read().isEmpty)
    }
    
    @Test("A message that the server dropped shows as not sent until the member removes it", arguments: [true, false])
    func notSent(isInRoom: Bool) async throws {
        let planned = remember("Salut", minutes: -10)
        PlanningServer.isInRoom = isInRoom
        #expect(planned.messages.isEmpty)
        
        await planned.load()
        #expect(planned.messages.map(\.wasNotSent) == [true])
        
        let afterRestart = PlannedMessages(client: client, file: file, urlSession: PlanningServer.urlSession)
        #expect(afterRestart.messages == planned.messages)
        
        try await afterRestart.cancel(afterRestart.messages[0])
        #expect(afterRestart.messages.isEmpty)
        #expect(file.read().isEmpty)
        #expect(!PlanningServer.requests.contains { $0.method == "POST" })
    }
    
    @Test("The phone stops looking for a message that is an hour late")
    func notSentLongAgo() async {
        let planned = remember("Salut", minutes: -70, wasNotSent: true)
        await planned.load()
        #expect(planned.messages.map(\.wasNotSent) == [true])
        #expect(!PlanningServer.requests.contains { $0.path.hasSuffix("/messages") })
    }
    
    @Test("A message that wasn't sent can be planned again")
    func planAgain() async throws {
        let planned = remember("Salut", minutes: -10)
        await planned.load()
        let message = try #require(planned.messages.first)
        #expect(message.wasNotSent)
        
        try await planned.replace(message, date: .now + 3600)
        #expect(planned.messages.map(\.wasNotSent) == [false])
        #expect(PlanningServer.bodies == ["Salut"])
    }
    
    @Test("Nobody gets a warning before it's clear that a message didn't arrive", arguments: [Trouble.tooEarly, .noConnection, .manyMessagesSince])
    func unclear(trouble: Trouble) async {
        let planned = remember("Salut", minutes: trouble == .tooEarly ? 0 : -10)
        PlanningServer.failsInRoom = trouble == .noConnection
        PlanningServer.arrived = trouble == .manyMessagesSince ? Array(repeating: "Altceva", count: 100) : []
        await planned.load()
        #expect(planned.messages.isEmpty)
        // One that may be further back in the room isn't looked for again.
        #expect(file.read().isEmpty == (trouble == .manyMessagesSince))
    }
    
    @Test("A message that another device cancelled before its time leaves no warning")
    func cancelledElsewhere() async {
        let planned = remember("Salut", minutes: 10)
        #expect(planned.messages.count == 1)
        await planned.load()
        #expect(planned.messages.isEmpty)
        #expect(file.read().isEmpty)
    }
    
    @Test("A list that the server made before a change doesn't undo the change")
    func lateAnswer() async throws {
        let planned = remember("Salut", minutes: -10)
        await planned.load()
        let message = try #require(planned.messages.first)
        
        PlanningServer.onList = { Task { try await planned.cancel(message) } }
        await planned.load()
        #expect(planned.messages.isEmpty)
        #expect(file.read().isEmpty)
    }
    
    // MARK: - Helpers
    
    enum Trouble { case tooEarly, noConnection, manyMessagesSince }
    
    @discardableResult
    private func plan(_ body: String, in minutes: Double) async throws -> PlannedMessage {
        try await planned.plan(.init(body: body), roomID: room, date: (.now + minutes * 60).roundedToMinute)
    }
    
    /// A phone that saw a planned message before it was closed.
    private func remember(_ body: String, minutes: Double, wasNotSent: Bool = false) -> PlannedMessages {
        try? file.write([.init(id: PlanningServer.id(body), roomID: room, date: .now + minutes * 60, content: .init(body: body), wasNotSent: wasNotSent)])
        return PlannedMessages(client: client, file: file, urlSession: PlanningServer.urlSession)
    }
}

// MARK: - Stand-ins

nonisolated extension RoomSDKMock {
    /// A room in which the member may write, without encryption at first. What they plan goes to ``PlanningServer``.
    convenience init(id: String, powerLevels: RoomPowerLevelsSDKMock) {
        self.init()
        powerLevels.canOwnUserSendMessageMessageReturnValue = true
        getPowerLevelsReturnValue = powerLevels
        membershipReturnValue = .joined
        latestEncryptionStateReturnValue = .notEncrypted
        sendDelayedEventEventTypeContentDelayMsRequestConfigOverrideClosure = { [weak self] type, content, delay, _ in
            let type = self?.latestEncryptionStateReturnValue == .encrypted ? "m.room.encrypted" : type
            return try await PlanningServer.plan(content, type: type, in: id, delay: Int(delay))
        }
    }
}

/// Plays our server: the list of planned messages, and a room in which some have arrived.
final nonisolated class PlanningServer: URLProtocol {
    struct Request {
        let method: String
        let path: String
        var query = ""
        let body: [String: Any]
    }
    
    nonisolated(unsafe) static var requests: [Request] = []
    nonisolated(unsafe) static var planned: [[String: Any]] = []
    /// The messages in the room, by their text, with the ID they had while they were planned.
    nonisolated(unsafe) static var arrived: [String] = []
    nonisolated(unsafe) static var longestDelay: Int? = 86_400_000
    nonisolated(unsafe) static var isInRoom = true
    nonisolated(unsafe) static var isDown = false
    nonisolated(unsafe) static var failsInRoom = false
    /// The method of the request whose answer gets lost.
    nonisolated(unsafe) static var losesNextAnswerTo: String?
    nonisolated(unsafe) static var isDownAfterLoss = false
    /// The ID of a message that can't be cancelled.
    nonisolated(unsafe) static var failsToCancel: String?
    nonisolated(unsafe) static var onList: (@MainActor () -> Void)?
    nonisolated(unsafe) static var onPlan: (@MainActor () async -> Void)?
    /// Why a message can't be planned, although the server can be reached.
    nonisolated(unsafe) static var refusal: ClientError?
    nonisolated(unsafe) static var arrivedType = "m.room.message"
    static let deviceID = "PHONE"
    
    static var urlSession: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlanningServer.self]
        return URLSession(configuration: configuration)
    }
    
    static var bodies: [String] {
        planned.compactMap { ($0["content"] as? [String: Any])?["body"] as? String }
    }
    
    static func reset() {
        (requests, planned, arrived, longestDelay) = ([], [], [], 86_400_000)
        (isInRoom, isDown, failsInRoom, isDownAfterLoss) = (true, false, false, false)
        (losesNextAnswerTo, failsToCancel, onList, onPlan) = (nil, nil, nil, nil)
        (refusal, arrivedType) = (nil, "m.room.message")
    }
    
    static func id(_ body: String) -> String {
        "planned-\(body)"
    }
    
    /// What the library does with a planned message. In an encrypted room the server can't see its content.
    static func plan(_ content: String, type: String, in room: String, delay: Int) async throws -> String {
        let content = try JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any] ?? [:]
        requests.append(.init(method: "PUT", path: "/rooms/\(room)", body: content))
        guard !isDown else { throw ClientError.Generic(msg: "No connection", details: nil) }
        if let refusal { throw refusal }
        
        let id = UUID().uuidString
        add(type == "m.room.encrypted" ? ["device_id": deviceID] : content, type: type, id: id, in: room, delay: delay)
        await onPlan?()
        guard !losesAnswer(to: "PUT") else { throw ClientError.Generic(msg: "Timeout", details: nil) }
        return id
    }
    
    static func add(_ body: String, in room: String, minutes: Int) {
        add(["msgtype": "m.text", "body": body], id: id(body), in: room, delay: minutes * 60000)
    }
    
    /// What a call leaves behind, so that a phone that loses its connection leaves the call.
    static func addCall(in room: String) {
        planned.append(["delay_id": "call", "room_id": room, "type": "org.matrix.msc3401.call.member", "state_key": "_@alice:example.com",
                        "delay_ms": 18000, "delayed_since_ts": now, "content": [String: String]()])
    }
    
    static func addEncrypted(in room: String, delay: Int, deviceID: String = deviceID) {
        add(["device_id": deviceID], type: "m.room.encrypted", id: UUID().uuidString, in: room, delay: delay)
    }
    
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { }
    
    override func startLoading() {
        guard let url = request.url, let method = request.httpMethod else { return }
        let body = request.bodyData.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let request = Request(method: method, path: url.path(percentEncoded: false), query: url.query(percentEncoded: false) ?? "", body: body)
        Self.requests.append(request)
        
        var (status, answer) = Self.isDown ? (502, [:]) : Self.answer(to: request)
        if Self.losesAnswer(to: method) {
            status = 504
        }
        // swiftlint:disable:next force_unwrapping
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        if let data = try? JSONSerialization.data(withJSONObject: answer) { client?.urlProtocol(self, didLoad: data) }
        client?.urlProtocolDidFinishLoading(self)
    }
    
    private static var now: Int {
        Int(Date.now.timeIntervalSince1970 * 1000)
    }
    
    private static func losesAnswer(to method: String) -> Bool {
        guard losesNextAnswerTo == method else { return false }
        losesNextAnswerTo = nil
        isDown = isDownAfterLoss
        return true
    }
    
    private static func add(_ content: [String: Any], type: String = "m.room.message", id: String, in room: String, delay: Int) {
        planned.append(["delay_id": id, "room_id": room, "type": type, "delay_ms": delay, "delayed_since_ts": now, "content": content])
    }
    
    private static func answer(to request: Request) -> (Int, [String: Any]) {
        let id = request.path.components(separatedBy: "/").last ?? ""
        switch request.method {
        case "POST":
            guard id != failsToCancel else { return (502, [:]) }
            guard let index = planned.firstIndex(where: { $0["delay_id"] as? String == id }) else { return (404, [:]) }
            planned.remove(at: index)
            return (200, [:])
        case _ where id == "capabilities":
            return (200, ["capabilities": longestDelay.map { ["org.matrix.msc4140.delayed_events": ["max_delay_ms": $0]] } ?? [:]])
        case _ where id == "delayed_events":
            let answer = ["delayed_events": planned]
            if let onList {
                DispatchQueue.main.sync { MainActor.assumeIsolated { onList() } }
            }
            return (200, answer)
        default:
            guard !failsInRoom else { return (502, [:]) }
            guard isInRoom else { return (403, [:]) }
            guard request.query.contains(arrivedType) else { return (200, ["chunk": [String]()]) }
            return (200, ["chunk": arrived.map { ["type": arrivedType, "origin_server_ts": now, "content": ["body": $0],
                                                  "unsigned": ["org.matrix.msc4140.delay_id": Self.id($0)]] }])
        }
    }
}
