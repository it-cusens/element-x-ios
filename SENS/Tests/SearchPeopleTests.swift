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

/// Runs against a stand-in for the homeserver, which only knows the room "General", its members and the list of offices in it.
final class SearchPeopleTests {
    private let client: ClientSDKMock
    private let urlSession: URLSession
    private let roles = Roles(updateInterval: .seconds(60), retryInterval: .seconds(60))
    private let now = Date.now
    
    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StandInProtocol.self]
        urlSession = URLSession(configuration: configuration)
        client = ClientSDKMock()
        client.userIdReturnValue = "@ana.pop:cusens.eu"
        client.sessionReturnValue = Session(accessToken: "ana", refreshToken: nil, userId: "@ana.pop:cusens.eu", deviceId: "PHONE",
                                            homeserverUrl: "https://matrix.example", oauthData: nil, slidingSyncVersion: .unstable)
        StandInProtocol.reset()
        StandInProtocol.answers[Self.directory] = (200, #"{"room_id": "!general", "servers": ["cusens.eu"]}"#)
        StandInProtocol.answers[Self.list] = (200, Self.offices)
        StandInProtocol.answers[Self.members] = (200, Self.people)
    }
    
    isolated deinit {
        StandInProtocol.reset()
    }
    
    // MARK: - Who is found
    
    @Test("People are found by their office, their branch or both, and by their name together with these", arguments: [
        ("Copresedinte Prahova", ["Maria Pop"]),
        ("prahova co-președinte", ["Maria Pop"]),
        ("prahova", ["Maria Pop", "Dan Pop"]),
        ("dan prahova", ["Dan Pop"]),
        ("coordonator IT", ["Ion Pop"]),
        ("Copresedinte Olt", []),
        ("filiala", []),
        ("general", []),
        ("Maria", [])
    ])
    func search(query: String, names: [String]) async throws {
        try await signIn()
        
        #expect(await roles.people(searchQuery: query).map(\.displayName) == names)
    }
    
    @Test("The highest offices come first, those of the whole party before the ones of a branch")
    func order() async throws {
        try await signIn()
        
        #expect(await roles.people(searchQuery: "vicepresedinte").map(\.displayName) == ["Ion Pop", "Dan Pop"])
        #expect(await roles.people(searchQuery: "presedinte").map(\.displayName) == ["Ion Pop", "Maria Pop", "Dan Pop"])
        #expect(await roles.people(searchQuery: "secretar").map(\.displayName) == ["Dan Pop", "fara.nume"])
    }
    
    @Test("People are found with their name and picture, or their short address without a name")
    func profile() async throws {
        try await signIn()
        
        let maria = try #require(await roles.people(searchQuery: "copresedinte prahova").first)
        #expect(maria.id == "@maria.pop:cusens.eu")
        #expect(maria.avatarURL == "mxc://cusens.eu/maria")
        #expect(await roles.people(searchQuery: "secretar general iasi").map(\.displayName) == ["fara.nume"])
    }
    
    @Test("Typing an office into a name doesn't help, and people who left General aren't found")
    func notFound() async throws {
        try await signIn()
        
        #expect(await roles.people(searchQuery: "copresedinte cluj").isEmpty)
        #expect(await roles.people(searchQuery: "copresedinte vaslui").isEmpty)
    }
    
    @Test("The office that the search was for is shown, otherwise the highest one")
    func shownOffice() async throws {
        try await signIn()
        
        #expect(roles.office(of: "@ion.pop:cusens.eu", name: "Ion Pop", searchQuery: "coordonare it") == "Coordonare · IT")
        #expect(roles.office(of: "@ion.pop:cusens.eu", name: "Ion Pop", searchQuery: "ion") == "Vicepreședinte")
        #expect(roles.office(of: "@ion.pop:cusens.eu", name: "Ion Pop", searchQuery: "") == "Vicepreședinte")
        #expect(roles.office(of: "@ana.pop:cusens.eu", name: "Ana Pop", searchQuery: "coordonare it") == nil)
    }
    
    // MARK: - Asking for the names
    
    @Test("The names are asked for once, and only when a search is for an office")
    func requests() async throws {
        try await signIn()
        
        _ = await roles.people(searchQuery: "Maria")
        #expect(memberRequests == 0)
        
        async let first = roles.people(searchQuery: "copres")
        async let second = roles.people(searchQuery: "copresedinte")
        #expect(await first == second)
        _ = await roles.people(searchQuery: "copresedinte prahova")
        #expect(memberRequests == 1)
    }
    
    @Test("Only the names of people with an office are kept")
    func onlyOffices() async throws {
        try await signIn()
        
        #expect(await names(after: 0) == ["Dan Pop", "Ion Pop", "Maria Pop", "fara.nume"])
    }
    
    @Test("The names are asked for again after an hour, while the search goes on with the old ones")
    func age() async throws {
        try await signIn()
        #expect(await names(after: 0).count == 4)
        #expect(await names(after: 59).count == 4)
        #expect(memberRequests == 1)
        
        StandInProtocol.answers[Self.members] = (200, #"{"joined": {"@maria.pop:cusens.eu": {"display_name": "Maria Ion"}}}"#)
        #expect(await names(after: 61).count == 4)
        await roles.profiles.loading?.value
        #expect(await names(after: 61) == ["Maria Ion"])
        #expect(memberRequests == 2)
    }
    
    @Test("The old names stay if the server can't be asked for new ones")
    func oldNames() async throws {
        try await signIn()
        #expect(await names(after: 0).count == 4)
        
        StandInProtocol.answers[Self.members] = (502, "")
        #expect(await names(after: 61).count == 4)
        await roles.profiles.loading?.value
        #expect(await names(after: 61).count == 4)
        #expect(memberRequests == 2)
    }
    
    @Test("Nobody is found while the server doesn't answer, and a search asks again after a minute")
    func unreachable() async throws {
        try await signIn()
        StandInProtocol.answers[Self.members] = (502, "")
        #expect(await names(after: 0).isEmpty)
        
        StandInProtocol.answers[Self.members] = (200, Self.people)
        #expect(await names(after: 0.5).isEmpty)
        #expect(memberRequests == 1)
        #expect(await names(after: 1.5).count == 4)
    }
    
    @Test("Another account starts without the names of the one before")
    func otherAccount() async throws {
        try await signIn()
        #expect(await roles.people(searchQuery: "copresedinte prahova").count == 1)
        
        StandInProtocol.answers[Self.list] = (403, "{}")
        roles.keepUpdated(for: client, urlSession: urlSession)
        #expect(await roles.people(searchQuery: "copresedinte prahova").isEmpty)
        #expect(await roles.profiles.load(for: ["@maria.pop:cusens.eu"], with: nil).isEmpty)
    }
    
    // MARK: - Helpers
    
    private static let directory = "/_matrix/client/v3/directory/room/%23general:cusens.eu"
    private static let list = "/_matrix/client/v3/rooms/!general/state/eu.cusens.offices?format=event"
    private static let members = "/_matrix/client/v3/rooms/!general/joined_members"
    
    private static let offices = """
    {"sender": "@bot-it:cusens.eu", "origin_server_ts": \(Int(Date.now.timeIntervalSince1970 * 1000)), "content": {"people": {
        "@maria.pop:cusens.eu": [{"en": "Copreședinte · Prahova"}],
        "@dan.pop:cusens.eu": [{"en": "Secretar General"}, {"en": "Vicepreședinte · Prahova"}],
        "@ion.pop:cusens.eu": [{"en": "Vicepreședinte"}, {"en": "Coordonare · IT"}],
        "@fara.nume:cusens.eu": [{"en": "Secretar General · Iași"}],
        "@plecat:cusens.eu": [{"en": "Copreședinte · Vaslui"}]
    }}}
    """
    private static let people = """
    {"joined": {
        "@maria.pop:cusens.eu": {"display_name": "Maria Pop", "avatar_url": "mxc://cusens.eu/maria"},
        "@dan.pop:cusens.eu": {"display_name": "Dan Pop", "avatar_url": null},
        "@ion.pop:cusens.eu": {"display_name": "Ion Pop"},
        "@fara.nume:cusens.eu": {"display_name": null},
        "@isteata:cusens.eu": {"display_name": "Copreședinte Cluj"}
    }}
    """
    
    private var memberRequests: Int {
        StandInProtocol.requests.count { $0.url?.path().hasSuffix("/joined_members") == true }
    }
    
    /// The names that a search has some minutes after now.
    private func names(after minutes: Double) async -> [String] {
        let profiles = await roles.profiles.load(for: Set(roles.byPerson.keys), with: roles.requests, now: now.addingTimeInterval(minutes * 60))
        return profiles.values.compactMap(\.displayName).sorted()
    }
    
    /// Gives the roles their account and waits for the list of offices.
    private func signIn() async throws {
        let offices = deferFulfillment(roles.observe(\.byPerson)) { $0.count == 5 }
        roles.keepUpdated(for: client, urlSession: urlSession)
        try await offices.fulfill()
    }
}

private final nonisolated class StandInProtocol: URLProtocol {
    /// Status and content by path. Anything else is an error, as on the real server.
    nonisolated(unsafe) static var answers: [String: (Int, String)] = [:]
    nonisolated(unsafe) static var requests: [URLRequest] = []
    
    static func reset() {
        answers = [:]
        requests = []
    }
    
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { }
    
    override func startLoading() {
        guard let url = request.url else { return }
        Self.requests.append(request)
        let (status, content) = Self.answers[url.path() + (url.query().map { "?\($0)" } ?? "")] ?? (400, "{}")
        
        // swiftlint:disable:next force_unwrapping
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(content.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
