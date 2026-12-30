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

/// What a request for confirmation says and sends, and the author's list.
final class ConfirmationsTests {
    private let roomID = "!room:example.com"
    private let confirmations: ReadConfirmations
    private var sent: [(type: String, content: [String: Any])] = []
    /// The message with this number isn't sent.
    private var failingMessage: Int?
    
    init() {
        ConfirmationsServer.reset()
        let client = ClientSDKMock(.init())
        let room = RoomSDKMock()
        client.getRoomRoomIdReturnValue = room
        confirmations = ReadConfirmations(client: client, urlSession: ConfirmationsServer.urlSession)
        room.sendRawEventTypeContentRequestConfigOverrideClosure = { [weak self] type, content, _ in
            try self?.send(type: type, content: content)
            return "$new"
        }
    }
    
    isolated deinit {
        ConfirmationsServer.reset()
    }
    
    // MARK: - Words
    
    @Test("The question quotes the announcement in one line and without marks", arguments: [
        ("Ședința se mută pe sâmbătă.", "Confirmă că ai citit: „Ședința se mută pe sâmbătă.”"),
        ("Bună!\n\nȘedința  se mută.", "Confirmă că ai citit: „Bună! Ședința se mută.”"),
        ("Citiți „Statutul” azi", "Confirmă că ai citit: „Citiți «Statutul» azi”"),
        ("Citiți “Statutul”\r\nazi\u{202E}", "Confirmă că ai citit: „Citiți «Statutul» azi”"),
        ("Super 👨‍👩‍👧", "Confirmă că ai citit: „Super 👨‍👩‍👧”"),
        ("a" + String(repeating: "\u{301}", count: 2000), "Confirmă că ai citit mesajul"),
        (String(repeating: "a", count: 81), "Confirmă că ai citit: „\(String(repeating: "a", count: 80))…”"),
        (" \n", "Confirmă că ai citit mesajul"),
        (nil, "Confirmă că ai citit mesajul")
    ])
    func question(text: String?, expected: String) {
        let question = ReadConfirmation.question(about: text)
        #expect(question == expected)
        #expect(isRequest(question))
    }
    
    @Test("The question names people and links as the message shows them")
    func questionWithMarkdown() {
        let question = ReadConfirmation.question(about: "[Ana](https://matrix.to/#/@ana:example.com), citește **azi** [documentul](https://example.com)")
        #expect(question == "Confirmă că ai citit: „Ana, citește azi documentul”")
    }
    
    @Test("A poll that says anything else stays a poll", arguments: [
        "Ești de acord?",
        "Confirmă că ai citit: „Statutul” și că ești de acord cu „tot”",
        "Confirmă că ai citit: „Statutul”\nși că ești de acord cu el”",
        "Confirmă că ai citit: „Statutul” și că ești de acord",
        "Confirmă că ai citit: „",
        "Confirmă că ai citit: „Statutul”\u{200D} și că ești de acord cu el”",
        "Confirmă că ai citit: „Statutul“ și ești de acord cu “tot”",
        "Confirmă că ai citit: „Statutul\r\nȘi că ești de acord cu el”",
        "Confirmă că ai citit: „Statutul\u{2028}Și că ești de acord cu el”",
        "Confirmă că ai citit: „Statutul\u{202E}”",
        "Confirmă că ai citit: „\(String(repeating: "a", count: 82))”",
        "Confirmă că ai citit mesajul și că ești de acord"
    ])
    func otherQuestions(question: String) {
        #expect(!isRequest(question))
    }
    
    @Test("A poll with other answers stays a poll")
    func otherAnswers() {
        let question = ReadConfirmation.question(about: "Salut")
        let answer = (id: ReadConfirmation.answerID, text: "Am citit")
        #expect(ReadConfirmation.isRequest(question: question, answers: [answer]))
        #expect(!ReadConfirmation.isRequest(question: question, answers: []))
        #expect(!ReadConfirmation.isRequest(question: question, answers: [(answer.id, "Sunt de acord")]))
        #expect(!ReadConfirmation.isRequest(question: question, answers: [("1", answer.text)]))
        #expect(!ReadConfirmation.isRequest(question: question, answers: [answer, ("2", "Nu")]))
    }
    
    // MARK: - Sending
    
    @Test("An announcement goes out as an ordinary message with the request below it")
    func announce() async throws {
        try await confirmations.announce(.init(body: "Salut", mentions: .init(room: true)), roomID: roomID)
        #expect(sent.map(\.type) == ["m.room.message", "org.matrix.msc3381.poll.start"])
        #expect(sent.first?.content["body"] as? String == "Salut")
        #expect((sent.first?.content["m.mentions"] as? [String: Bool]) == ["room": true])
        
        let request = try #require(sent.last?.content)
        #expect(request["m.relates_to"] == nil)
        #expect(request["msgtype"] as? String == "m.notice") // The announcement notifies everyone, so the request doesn't.
        #expect(request["org.matrix.msc1767.text"] as? String == "Confirmă că ai citit: „Salut”\n1. Am citit")
        let poll = try #require(request["org.matrix.msc3381.poll.start"] as? [String: Any])
        #expect(poll["max_selections"] as? Int == 1)
        #expect(poll["kind"] as? String == "org.matrix.msc3381.poll.disclosed")
        #expect((poll["question"] as? [String: String])?["org.matrix.msc1767.text"] == "Confirmă că ai citit: „Salut”")
        #expect(poll["answers"] as? [[String: String]] == [["id": "eu.cusens.read_confirmation.read", "org.matrix.msc1767.text": "Am citit"]])
    }
    
    @Test("A request for an older message is an answer to it")
    func ask() async throws {
        try await confirmations.ask(about: .init(eventID: "$message", text: nil), roomID: roomID)
        #expect(sent.map(\.type) == ["org.matrix.msc3381.poll.start"])
        let relation = try #require(sent.first?.content["m.relates_to"] as? [String: [String: String]])
        #expect(relation == ["m.in_reply_to": ["event_id": "$message"]])
        #expect(sent.first?.content["msgtype"] == nil) // Nothing else says that there's something to confirm.
    }
    
    @Test("The author hears whether the announcement itself went out")
    func announceOffline() async {
        failingMessage = 0
        await #expect(throws: MockError.self) { try await confirmations.announce(.init(body: "Salut"), roomID: roomID) }
        #expect(sent.isEmpty)
        
        failingMessage = 1
        await #expect(throws: ReadConfirmations.Failure.onlyAnnounced) { try await confirmations.announce(.init(body: "Salut"), roomID: roomID) }
        #expect(sent.map(\.type) == ["m.room.message"])
    }
    
    // MARK: - From our server
    
    @Test("Everyone's last answer counts, on all pages of the answer")
    func confirmationsFromServer() async {
        ConfirmationsServer.answers = ["""
        {"chunk": [\(answer("ana")), \(answer("bob", answers: "[]")), {"sender": "@eva", "content": {}}], "next_batch": "2"}
        """, """
        {"chunk": [\(answer("bob")), \(answer("dan", answers: "5")), \(answer("eva"))]}
        """].map { (200, $0) }
        #expect(await confirmations.confirmations(of: "$request", roomID: roomID) == ["@ana", "@eva"])
        let path = "/_matrix/client/v1/rooms/!room:example.com/relations/$request/m.reference/org.matrix.msc3381.poll.response?limit=500"
        #expect(ConfirmationsServer.requests == [path, path + "&from=2"])
        
        ConfirmationsServer.answers = [(500, "{}")]
        #expect(await confirmations.confirmations(of: "$request", roomID: roomID) == nil)
    }
    
    @Test("Our server says who is in which branch, and without it there are none")
    func branches() async {
        ConfirmationsServer.answers = [(200, #"{"branches": {"Filiala Cluj": ["@ana:example.com"]}}"#)]
        #expect(await confirmations.branches(roomID: roomID) == ["Filiala Cluj": ["@ana:example.com"]])
        #expect(ConfirmationsServer.requests == ["/_synapse/client/eu.cusens/room_branches?room_id=!room:example.com"])
        
        ConfirmationsServer.answers = [(403, #"{"errcode": "M_FORBIDDEN"}"#)]
        #expect(await confirmations.branches(roomID: roomID).isEmpty)
        ConfirmationsServer.answers = [(404, #"{"errcode": "M_UNRECOGNIZED"}"#)]
        #expect(await confirmations.branches(roomID: roomID).isEmpty)
    }
    
    @Test("The list goes by branch in the order of the alphabet, and those without a branch of their own come last")
    func byBranch() {
        let readers = Readers(["@ana", "@bob", "@dan", "@eva", "@ion", "@ina"], confirmations: ["@bob", "@ion", "@left"])
        #expect(readers.confirmed == ["@bob", "@ion"])
        #expect(readers.missing == ["@ana", "@dan", "@eva", "@ina"])
        
        let groups = readers.byBranch(["Filiala Iași": ["@dan", "@ion"], "Filiala Șoimari": ["@ina"], "Filiala Cluj": ["@bob", "@ana", "@ion", "@other"]])
        #expect(groups == [.init(branch: .named("Cluj"), readers: Readers(["@bob", "@ana"], confirmations: ["@bob"])),
                           .init(branch: .named("Iași"), readers: Readers(["@dan"], confirmations: [])),
                           .init(branch: .named("Șoimari"), readers: Readers(["@ina"], confirmations: [])),
                           .init(branch: .severalBranches, readers: Readers(["@ion"], confirmations: ["@ion"])),
                           .init(branch: .noBranch, readers: Readers(["@eva"], confirmations: []))])
    }
    
    @Test("A single group stays one list of names")
    func oneBranch() {
        let readers = Readers(["@ana", "@bob"], confirmations: [])
        #expect(readers.byBranch([:]).isEmpty)
        #expect(readers.byBranch(["Filiala Cluj": ["@ana", "@bob"]]).isEmpty)
        #expect(readers.byBranch(["Filiala Cluj": ["@ana"]]).count == 2)
    }
    
    // MARK: - Helpers
    
    private func answer(_ name: String, answers: String = #"["eu.cusens.read_confirmation.read"]"#) -> String {
        #"{"sender": "@\#(name)", "content": {"org.matrix.msc3381.poll.response": {"answers": \#(answers)}}}"#
    }
    
    private func isRequest(_ question: String) -> Bool {
        ReadConfirmation.isRequest(question: question, answers: ReadConfirmation.answers)
    }
    
    private func send(type: String, content: String) throws {
        guard sent.count != failingMessage else { throw MockError.generic }
        try sent.append((type, JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any] ?? [:]))
    }
}

private enum MockError: Error {
    case generic
}

/// Plays our server for the questions about confirmations and branches.
final nonisolated class ConfirmationsServer: URLProtocol {
    /// One for each request. The last one is for all that follow.
    nonisolated(unsafe) static var answers = [(404, "{}")]
    nonisolated(unsafe) static var requests: [String] = []
    
    static var urlSession: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ConfirmationsServer.self]
        return URLSession(configuration: configuration)
    }
    
    static func reset() {
        (answers, requests) = ([(404, "{}")], [])
    }
    
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { }
    
    override func startLoading() {
        guard let url = request.url, let answer = Self.answers.first else { return }
        if Self.answers.count > 1 {
            Self.answers.removeFirst()
        }
        Self.requests.append("\(url.path(percentEncoded: false))?\(url.query(percentEncoded: false) ?? "")")
        // swiftlint:disable:next force_unwrapping
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: answer.0, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.1.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
