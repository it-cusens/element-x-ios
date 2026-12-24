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

/// Runs against a stand-in for the homeserver, which only knows the room "General" and the list of offices in it.
final class RolesTests {
    private let client = RolesTests.makeClient(accessToken: "ana")
    private let urlSession: URLSession
    private let requests: MemberRequests
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let roles = Roles(updateInterval: .milliseconds(10), retryInterval: .milliseconds(10))
    
    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StandInProtocol.self]
        urlSession = URLSession(configuration: configuration)
        requests = MemberRequests(client: client, keyServiceURL: "https://keys.example", urlSession: urlSession)
        StandInProtocol.reset()
        StandInProtocol.answers[Self.directory] = (200, #"{"room_id": "!general", "servers": ["cusens.eu"]}"#)
    }
    
    isolated deinit {
        StandInProtocol.reset()
    }
    
    // MARK: - The list
    
    @Test("Everyone's offices are read in the app's language, the highest first")
    func languages() async throws {
        answer(with: people)
        
        #expect(try await requests.roles(language: "ro", now: now) == ["@maria.pop:cusens.eu": ["Vicepreședinte", "Coordonare · IT"],
                                                                       "@ion.pop:cusens.eu": ["Co-președinte · Cluj"]])
        #expect(try await requests.roles(language: "en", now: now)["@ion.pop:cusens.eu"] == ["Co-president · Cluj"])
        #expect(try await requests.roles(language: "de", now: now)["@ion.pop:cusens.eu"] == ["Co-president · Cluj"], "Other languages show English")
        #expect(StandInProtocol.requests.map { $0.value(forHTTPHeaderField: "Authorization") } == Array(repeating: "Bearer ana", count: 6))
    }
    
    @Test("Nobody but our bot can give someone an office", arguments: ["@maria.pop:cusens.eu", "@bot-it:example.com", "@bot-it2:cusens.eu"])
    func otherWriter(sender: String) async {
        await showEveryone()
        
        answer(with: people, sender: sender)
        #expect(await roles.update(with: requests, now: now))
        #expect(roles.byPerson.isEmpty)
    }
    
    @Test("A list that the bot no longer renews isn't shown", arguments: [(49, true), (51, false)])
    func age(hours: Double, isShown: Bool) async {
        answer(with: people, writtenAt: now.addingTimeInterval(-hours * 60 * 60))
        
        #expect(await roles.update(with: requests, now: now))
        #expect(roles.byPerson.isEmpty != isShown)
    }
    
    @Test("Someone who leaves an office loses it with the next answer")
    func leavesOffice() async {
        await showEveryone()
        
        answer(with: onlyIon)
        await roles.update(with: requests, now: now)
        #expect(Array(roles.byPerson.keys) == ["@ion.pop:cusens.eu"])
    }
    
    @Test("All offices go when the server no longer hands out the list", arguments: [403, 404])
    func noList(status: Int) async {
        await showEveryone()
        
        StandInProtocol.answers[Self.list] = (status, "{}")
        #expect(await roles.update(with: requests, now: now))
        #expect(roles.byPerson.isEmpty)
    }
    
    @Test("All offices go when the list was taken back")
    func takenBack() async {
        await showEveryone()
        
        StandInProtocol.answers[Self.list] = (200, #"{"sender": "@bot-it:cusens.eu", "origin_server_ts": \#(milliseconds(now)), "content": {}}"#)
        #expect(await roles.update(with: requests, now: now))
        #expect(roles.byPerson.isEmpty)
    }
    
    @Test("Offices stay for an hour when the server can't be reached, then they go")
    func unreachable() async {
        await showEveryone()
        
        StandInProtocol.answers[Self.list] = (502, "")
        #expect(await roles.update(with: requests, now: now.addingTimeInterval(59 * 60)) == false)
        #expect(!roles.byPerson.isEmpty)
        #expect(await roles.update(with: requests, now: now.addingTimeInterval(61 * 60)) == false)
        #expect(roles.byPerson.isEmpty)
    }
    
    // MARK: - Asking again
    
    @Test("The app asks again after a failure and after an answer")
    func repeats() async throws {
        answer(with: people, writtenAt: .now)
        let firstAnswer = StandInProtocol.answers[Self.list]
        StandInProtocol.answers[Self.list] = (502, "")
        StandInProtocol.onListRequest = { StandInProtocol.answers[Self.list] = firstAnswer }
        
        let everyone = deferFulfillment(roles.observe(\.byPerson)) { $0.count == 2 }
        roles.keepUpdated(for: client, urlSession: urlSession)
        #expect(roles.byPerson.isEmpty)
        try await everyone.fulfill()
        
        StandInProtocol.onListRequest = nil
        let fewer = deferFulfillment(roles.observe(\.byPerson)) { $0.count == 1 }
        answer(with: onlyIon, writtenAt: .now)
        try await fewer.fulfill()
    }
    
    @Test("Another account starts without offices and gets its own answer")
    func otherAccount() async throws {
        answer(with: people, writtenAt: .now)
        let everyone = deferFulfillment(roles.observe(\.byPerson)) { $0.count == 2 }
        roles.keepUpdated(for: client, urlSession: urlSession)
        try await everyone.fulfill()
        
        let otherClient = Self.makeClient(accessToken: "ion")
        answer(with: onlyIon, writtenAt: .now)
        let fewer = deferFulfillment(roles.observe(\.byPerson)) { $0.count == 1 }
        roles.keepUpdated(for: otherClient, urlSession: urlSession)
        #expect(roles.byPerson.isEmpty)
        try await fewer.fulfill()
        
        #expect(StandInProtocol.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer ion")
    }
    
    @Test("A request that is stopped by a change of account changes nothing")
    func stoppedRequest() async {
        await showEveryone()
        
        StandInProtocol.answers[Self.list] = StandInProtocol.noAnswer
        let update = Task { await roles.update(with: requests, now: now.addingTimeInterval(61 * 60)) }
        StandInProtocol.onListRequest = { DispatchQueue.global().async { update.cancel() } }
        
        #expect(await update.value == false)
        #expect(roles.byPerson.count == 2)
    }
    
    @Test("All offices go when the member signs out")
    func signOut() async throws {
        answer(with: people, writtenAt: .now)
        var signedIn: ClientSDKMock? = Self.makeClient(accessToken: "ion")
        let everyone = deferFulfillment(roles.observe(\.byPerson)) { $0.count == 2 }
        try roles.keepUpdated(for: #require(signedIn), urlSession: urlSession)
        try await everyone.fulfill()
        
        let nobody = deferFulfillment(roles.observe(\.byPerson)) { $0.isEmpty }
        signedIn = nil
        try await nobody.fulfill()
    }
    
    // MARK: - Helpers
    
    private static let directory = "/_matrix/client/v3/directory/room/%23general:cusens.eu"
    private nonisolated static let list = "/_matrix/client/v3/rooms/!general/state/eu.cusens.offices?format=event"
    
    private let people = """
    {"@maria.pop:cusens.eu": [{"ro": "Vicepreședinte", "en": "Vice-president"}, {"ro": "Coordonare · IT", "en": "Coordinator · IT"}],
     "@ion.pop:cusens.eu": [{"ro": "Co-președinte · Cluj", "en": "Co-president · Cluj"}],
     "@fara.functie:cusens.eu": []}
    """
    private let onlyIon = #"{"@ion.pop:cusens.eu": [{"ro": "Co-președinte · Cluj", "en": "Co-president · Cluj"}]}"#
    
    private static func makeClient(accessToken: String) -> ClientSDKMock {
        let client = ClientSDKMock()
        client.userIdReturnValue = "@\(accessToken):cusens.eu"
        client.sessionReturnValue = Session(accessToken: accessToken, refreshToken: nil, userId: "@\(accessToken):cusens.eu", deviceId: "PHONE",
                                            homeserverUrl: "https://matrix.example", oauthData: nil, slidingSyncVersion: .unstable)
        return client
    }
    
    private func answer(with people: String, sender: String = "@bot-it:cusens.eu", writtenAt: Date? = nil) {
        StandInProtocol.answers[Self.list] = (200, """
        {"type": "eu.cusens.offices", "state_key": "", "room_id": "!general", "event_id": "$1", "sender": "\(sender)",
         "origin_server_ts": \(milliseconds(writtenAt ?? now)), "content": {"updated_at": "2027-01-15T08:00:00Z", "people": \(people)}}
        """)
    }
    
    private func showEveryone() async {
        answer(with: people)
        await roles.update(with: requests, now: now)
        #expect(roles.of("@maria.pop:cusens.eu").count == 2)
        #expect(roles.of("@ion.pop:cusens.eu").count == 1)
        #expect(roles.byPerson.count == 2)
    }
    
    private func milliseconds(_ date: Date) -> Int {
        Int(date.timeIntervalSince1970 * 1000)
    }
}

private final nonisolated class StandInProtocol: URLProtocol {
    static let noAnswer = (0, "")
    
    /// Status and content by path. Anything else is an error, as on the real server.
    nonisolated(unsafe) static var answers: [String: (Int, String)] = [:]
    nonisolated(unsafe) static var requests: [URLRequest] = []
    /// Called while the server is working on its answer for the list.
    nonisolated(unsafe) static var onListRequest: (@Sendable () -> Void)?
    
    static func reset() {
        answers = [:]
        requests = []
        onListRequest = nil
    }
    
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { }
    
    override func startLoading() {
        guard let url = request.url else { return }
        Self.requests.append(request)
        let (status, content) = Self.answers[url.path() + (url.query().map { "?\($0)" } ?? "")] ?? (400, "{}")
        if url.path().contains("/state/") { Self.onListRequest?() }
        guard status != Self.noAnswer.0 else { return }
        
        // swiftlint:disable:next force_unwrapping
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(content.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
