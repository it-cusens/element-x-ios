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

/// Runs against a stand-in for our server, which passes on Authentik's list.
struct AppsTests {
    private let memberApps: MemberApps
    
    init() {
        AppsServer.reset()
        let client = ClientSDKMock()
        client.sessionReturnValue = Session(accessToken: "ana", refreshToken: nil, userId: "@ana:example.com", deviceId: "PHONE",
                                            homeserverUrl: "https://matrix.example", oauthData: nil, slidingSyncVersion: .unstable)
        memberApps = MemberApps(client: client, urlSession: AppsServer.urlSession)
    }
    
    @Test("The app asks with the member's own session, and shows the apps in the server's order")
    func list() async throws {
        #expect(memberApps.loadState == .loading)
        
        AppsServer.answer = (200, """
        [{"id": "docs", "name": "Docs", "description": "Ghidurile SENS.", "url": "https://docs.example.com/", "icon": "data:image/png;base64,aWNvbg=="},
         {"id": "plan", "name": "Plan", "description": "", "url": "https://plan.example.com/", "icon": null}]
        """)
        await memberApps.load()
        
        #expect(memberApps.loadState == .loaded)
        #expect(memberApps.apps.map(\.name) == ["Docs", "Plan"])
        #expect(memberApps.apps.first?.url == "https://docs.example.com/")
        #expect(memberApps.apps.map(\.iconData) == [Data("icon".utf8), nil])
        let request = try #require(AppsServer.requests.first)
        #expect(AppsServer.requests.count == 1)
        #expect(request.url == SENSConfiguration.keyServiceURL.appending(path: "apps"))
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer ana")
    }
    
    @Test("An app that the member may no longer open goes with the next answer")
    func appTakenAway() async {
        AppsServer.answer = (200, Self.docsAndPlan)
        await memberApps.load()
        
        AppsServer.answer = (200, Self.docs)
        await memberApps.load()
        
        #expect(memberApps.apps.map(\.id) == ["docs"])
        
        AppsServer.answer = (200, "[]")
        await memberApps.load()
        #expect(memberApps.apps.isEmpty)
        #expect(memberApps.loadState == .loaded)
    }
    
    @Test("Only web addresses can be opened")
    func addresses() async {
        AppsServer.answer = (200, Self.docsAndPlan.replacing("https://plan.example.com/", with: "tel:112"))
        await memberApps.load()
        
        #expect(memberApps.apps.map(\.id) == ["docs"])
    }
    
    @Test("Without an answer the screen says so, and shows the apps as soon as there is one", arguments: [404, 502])
    func notReachable(status: Int) async {
        AppsServer.answer = (status, "")
        await memberApps.load()
        #expect(memberApps.loadState == .failed)
        #expect(memberApps.apps.isEmpty)
        
        AppsServer.answer = (200, Self.docsAndPlan)
        await memberApps.load()
        #expect(memberApps.loadState == .loaded)
        #expect(memberApps.apps.count == 2)
    }
    
    @Test("Trying again shows that something happens")
    func tryAgain() async {
        AppsServer.answer = (502, "")
        await memberApps.load()
        
        AppsServer.answer = nil
        let load = Task { await memberApps.load() }
        await withCheckedContinuation { continuation in
            AppsServer.onRequest = { continuation.resume() }
        }
        #expect(memberApps.loadState == .loading)
        load.cancel()
        await load.value
    }
    
    @Test("The apps stay when the server can't be reached later", arguments: [(502, ""), (200, "<html>")])
    func laterFailure(answer: (Int, String)) async {
        AppsServer.answer = (200, Self.docsAndPlan)
        await memberApps.load()
        
        AppsServer.answer = answer
        await memberApps.load()
        #expect(memberApps.apps.count == 2)
    }
    
    @Test("Going to another tab while the apps load isn't a failure")
    func otherTab() async {
        AppsServer.answer = nil
        let load = Task { await memberApps.load() }
        AppsServer.onRequest = { DispatchQueue.global().async { load.cancel() } }
        await load.value
        
        #expect(memberApps.loadState == .loading)
    }
    
    @Test("The tab beside the conversations has our name in the member's language")
    func tab() {
        let tab = NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>.Tab.sensApps(memberApps)
        
        #expect(tab.details.tag == .apps)
        #expect(["Apps", "Aplicații"].contains(tab.details.title))
    }
    
    // MARK: - Helpers
    
    private static let docs = #"[{"id": "docs", "name": "Docs", "description": "", "url": "https://docs.example.com/", "icon": null}]"#
    private static let docsAndPlan = """
    [{"id": "docs", "name": "Docs", "description": "", "url": "https://docs.example.com/", "icon": null},
     {"id": "plan", "name": "Plan", "description": "", "url": "https://plan.example.com/", "icon": null}]
    """
}

private final nonisolated class AppsServer: URLProtocol {
    /// Status and content. `nil` is a server that never answers.
    nonisolated(unsafe) static var answer: (Int, String)?
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var onRequest: (@Sendable () -> Void)?
    
    static var urlSession: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AppsServer.self]
        return URLSession(configuration: configuration)
    }
    
    static func reset() {
        answer = nil
        requests = []
        onRequest = nil
    }
    
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { }
    
    override func startLoading() {
        Self.requests.append(request)
        Self.onRequest?()
        guard let url = request.url, let (status, content) = Self.answer else { return }
        
        // swiftlint:disable:next force_unwrapping
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(content.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
