//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// The messages that a member has planned. The server keeps them, so all of the member's devices show the same ones.
///
/// In an encrypted room a message is encrypted when it's planned. So whoever joins before it arrives can't read it, and the
/// member's other devices only know that there is one.
///
/// When the sender may no longer write in the room at that time, the server drops the message without telling anyone. So the
/// phone remembers what it saw planned, and looks in the room for what has gone from the server's list.
@Observable final class PlannedMessages {
    enum Failure: Error {
        case mayNotWrite, timeHasPassed, noConnection
        /// The server or the library didn't take the message, and the connection isn't the reason.
        case notPlanned
        /// The message was sent before the member could change or cancel it, or another device cancelled or changed it.
        case noLongerPlanned
        /// The connection was lost in the middle of a change. The new message is planned, and maybe the old one still is.
        case oldOneMayRemain
    }
    
    enum LoadState { case loading, loaded, failed }
    
    /// What the server will send, and what it didn't send. The next one comes first.
    private(set) var messages: [PlannedMessage] = []
    private(set) var loadState = LoadState.loading
    /// How far ahead members can plan. `nil` until the server has said so, and if it doesn't send anything later.
    private(set) var longestDelay: TimeInterval?
    
    /// Also has the messages whose time has just passed, until it's clear if they arrived.
    @ObservationIgnored private var known: [PlannedMessage] {
        didSet {
            messages = Self.shown(known)
            guard known != oldValue else { return }
            do {
                try file?.write(known)
            } catch {
                MXLog.error("[SENS] Can't remember the planned messages: \(error)")
            }
        }
    }
    
    private struct Attempt {
        let content: PlannedMessage.Content
        let roomID: String
        let date: Date
        let oldIDs: Set<String>
        
        func planned(_ message: PlannedMessage) -> Bool {
            !oldIDs.contains(message.id) && message.roomID == roomID && message.date == date
                && (message.content == content || message.content == nil && !message.isFromOtherDevice)
        }
    }
    
    /// The last message without an answer from the server, until it's clear that the server doesn't have it.
    @ObservationIgnored private var unanswered: Attempt?
    /// Grows with each request for the list and with each change, so that a late answer doesn't undo something newer.
    @ObservationIgnored private var version = 0
    @ObservationIgnored private var nextLoad: Task<Void, Never>?
    
    /// How far the clocks of the phone and the server may be apart, in seconds.
    private let clockDifference: TimeInterval = 60
    private let requests: MemberRequests?
    private let file: PlannedMessagesFile?
    private let settings: AccountSettings?
    
    /// - Parameters:
    ///   - client: The signed-in member. Without one, as in previews, nothing asks a server.
    ///   - file: Where the phone remembers the messages, until the member signs out.
    ///   - settings: For the names of the branches.
    ///   - urlSession: The session for requests to the server.
    init(client: ClientProtocol?, file: PlannedMessagesFile? = nil, settings: AccountSettings? = nil, urlSession: URLSession = .shared) {
        requests = client.map { MemberRequests(client: $0, keyServiceURL: SENSConfiguration.keyServiceURL, urlSession: urlSession) }
        self.file = file
        self.settings = settings
        known = file?.read() ?? []
        messages = Self.shown(known)
    }
    
    /// Asks the server for the list. Without an answer everything stays as it is.
    /// - Returns: Whether the list is now the server's.
    @discardableResult
    func load() async -> Bool {
        // A screen that closes doesn't stop it, because others wait for the same list.
        await Task { await loadList() }.value
    }
    
    @discardableResult
    func plan(_ content: PlannedMessage.Content, roomID: String, date: Date) async throws -> PlannedMessage {
        guard let room = try requests?.client.getRoom(roomId: roomID), room.membership() == .joined,
              try await room.getPowerLevels().canOwnUserSendMessage(message: room.latestEncryptionState() == .encrypted ? .roomEncrypted : .roomMessage)
        else { throw Failure.mayNotWrite }
        guard date > .now else { throw Failure.timeHasPassed }
        
        let shownDate = date.roundedToMinute
        if let unanswered, unanswered.content == content, unanswered.roomID == roomID, unanswered.date == shownDate {
            // The server can have the message from the last try.
            guard await load() else { throw Failure.noConnection }
            if let message = known.first(where: unanswered.planned) {
                self.unanswered = nil
                return message
            }
        }
        
        let attempt = Attempt(content: content, roomID: roomID, date: shownDate, oldIDs: Set(known.map(\.id)))
        do {
            // Without a second try: with 100 planned messages the server says to wait until the next one is sent.
            let id = try await room.sendDelayedEvent(eventType: "m.room.message",
                                                     content: String(decoding: JSONEncoder().encode(content), as: UTF8.self),
                                                     delayMs: UInt64(PlannedMessage.delay(until: date)),
                                                     requestConfigOverride: .init(retryLimit: 0, timeout: 30000))
            let message = PlannedMessage(id: id, roomID: roomID, date: shownDate, content: content)
            change {
                $0.removeAll { $0.id == id } // The list can have loaded before the answer came.
                $0.append(message)
            }
            return message
        } catch let error as ClientError {
            if case .MatrixApi = error { throw error } // The server's own no.
            unanswered = attempt
            guard await load() else { throw error }
            guard let message = known.first(where: attempt.planned) else { throw Failure.notPlanned }
            unanswered = nil
            return message
        }
    }
    
    /// Cancels a planned message, or forgets one that wasn't sent.
    func cancel(_ message: PlannedMessage) async throws {
        if !message.wasNotSent {
            switch await takeBack(message) {
            case .done: break
            case .failed(let error), .unknown(let error): throw error
            case .notFound:
                // Another device can have cancelled it. If it was sent instead, the member has to know.
                guard message.date > .now + clockDifference, try await requests?.hasArrived(message) == false else {
                    await load()
                    throw Failure.noLongerPlanned
                }
            }
        }
        change { $0.removeAll { $0.id == message.id } }
    }
    
    /// The server can't change a planned message, so another one takes its place. The new one comes first, and stays if it isn't
    /// clear what happened to the old one: the member sees both then, and none is lost.
    /// - Returns: The new message.
    @discardableResult
    func replace(_ message: PlannedMessage, content: PlannedMessage.Content? = nil, date: Date? = nil) async throws -> PlannedMessage {
        guard let content = content ?? message.content, date != nil || message.date > .now else {
            await load()
            throw Failure.noLongerPlanned
        }
        
        let new = try await plan(content, roomID: message.roomID, date: date ?? message.date)
        if !message.wasNotSent {
            switch await takeBack(message) {
            case .done: break
            case .unknown: throw Failure.oldOneMayRemain
            case .failed(let error):
                try? await cancel(new)
                throw error
            case .notFound:
                try? await cancel(new)
                await load()
                throw Failure.noLongerPlanned
            }
        }
        change { $0.removeAll { $0.id == message.id } }
        return new
    }
    
    /// The room with its branch, for example "Anunțuri · Cluj". `nil` if the phone doesn't know the room any more.
    func roomName(of message: PlannedMessage) -> String? {
        guard let name = try? requests?.client.getRoom(roomId: message.roomID)?.displayName() else { return nil }
        return settings?.nseSpaceNamesSnapshot[message.roomID].map { name.withSpaceName($0) } ?? name
    }
    
    /// Whether someone could join the room before a message arrives, and might not be able to read it then.
    func isEncryptedGroup(_ roomID: String) async -> Bool {
        guard let room = try? requests?.client.getRoom(roomId: roomID), room.encryptionState() == .encrypted else { return false }
        let isPrivateChat = await room.isDirect() && room.activeMembersCount() <= 2
        return !isPrivateChat
    }
    
    // MARK: - Private
    
    private enum TakingBack {
        case done
        /// The server doesn't have it any more: it was sent, or another device cancelled or changed it.
        case notFound
        /// The message is still planned.
        case failed(Error)
        /// Neither the server's answer nor its list arrived.
        case unknown(Error)
    }
    
    private func takeBack(_ message: PlannedMessage) async -> TakingBack {
        do {
            try await requests?.cancelPlannedMessage(message.id)
            return .done
        } catch MemberRequests.Failure.status(404) {
            return .notFound
        } catch {
            guard await load() else { return .unknown(error) }
            guard !known.contains(where: { $0.id == message.id }) else { return .failed(error) }
            // Only the answer got lost, unless it was just being sent.
            return message.date > .now + clockDifference ? .done : .notFound
        }
    }
    
    private func loadList() async -> Bool {
        guard let requests else { return false }
        version += 1
        let version = version
        defer { scheduleNextLoad() }
        
        do {
            if longestDelay == nil {
                longestDelay = try await requests.longestDelay()
            }
            guard longestDelay != nil else {
                loadState = .loaded
                return false
            }
            
            let planned = try await requests.plannedMessages().map(withContent)
            let missing = await stillMissing(known.filter { message in !planned.contains { $0.id == message.id } })
            guard version == self.version else { return false }
            known = (planned + missing).sorted { $0.date < $1.date }
            if let unanswered, !known.contains(where: unanswered.planned) {
                self.unanswered = nil
            }
            loadState = .loaded
            return true
        } catch {
            MXLog.error("[SENS] Can't load the planned messages: \(error)")
            guard version == self.version else { return false }
            loadState = .failed
            messages = Self.shown(known)
            return false
        }
    }
    
    /// The server has no text for an encrypted message, but this phone can have planned it.
    private func withContent(_ message: PlannedMessage) -> PlannedMessage {
        var message = message
        message.content = message.content ?? known.first { $0.id == message.id }?.content
        if message.content == nil, let unanswered, unanswered.planned(message) {
            message.content = unanswered.content
        }
        return message
    }
    
    /// The messages that have gone from the server's list without a trace.
    private func stillMissing(_ messages: [PlannedMessage]) async -> [PlannedMessage] {
        var missing: [PlannedMessage] = []
        // Before its time only the member can have taken a message off the list, on another device.
        for var message in messages where message.date < .now + clockDifference {
            // After trouble on the server a message can come late, but not for hours.
            let isFinal = message.wasNotSent && message.date < .now - 3600
            if !isFinal {
                do {
                    guard try await requests?.hasArrived(message) == false else { continue }
                    message.wasNotSent = message.date < .now - clockDifference
                } catch {
                    MXLog.error("[SENS] Can't look for a planned message: \(error)")
                }
            }
            missing.append(message)
        }
        return missing
    }
    
    private static func shown(_ known: [PlannedMessage]) -> [PlannedMessage] {
        known.filter { $0.wasNotSent || $0.date > .now }
    }
    
    private func change(_ change: (inout [PlannedMessage]) -> Void) {
        version += 1
        var changed = known
        change(&changed)
        known = changed.sorted { $0.date < $1.date }
        scheduleNextLoad()
    }
    
    /// Loads again when the next message is due, to see if it arrived, and a minute after a failure.
    private func scheduleNextLoad() {
        nextLoad?.cancel()
        let next = known.first { !$0.wasNotSent }?.date
        guard next != nil || loadState == .failed else { return }
        let untilNext = next.map { $0 > .now ? $0.timeIntervalSinceNow + 5 : 60 } ?? 60
        let delay = loadState == .failed ? min(untilNext, 60) : untilNext
        nextLoad = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.nextLoad = nil
            await self?.load()
        }
    }
}

// MARK: - Mocks

extension PlannedMessages {
    /// Shows messages without a server.
    convenience init(mock messages: [PlannedMessage]) {
        self.init(client: nil)
        known = messages
        self.messages = Self.shown(messages) // `didSet` isn't called in an initializer.
        longestDelay = 24 * 60 * 60
        loadState = .loaded
    }
}
