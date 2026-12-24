//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// The private servers that `server.sh` starts.
enum TestServer {
    static let homeserver = URL(string: "https://localhost:8448")!
    static let signIn = URL(string: "https://localhost:8449")!
}

/// A made-up member on the private server.
struct Member {
    /// What a new device needs to be signed in without the web page.
    struct DeviceSession {
        let deviceID: String
        let accessToken: String
    }
    
    let id: String
    let name: String
    let password = "parola-de-test"
    
    var userID: String { "@\(name):sens.test" }
    
    /// Makes a new account, so that no test depends on what another one left behind.
    static func new() async throws -> Member {
        let name = "ana-\(UUID().uuidString.prefix(8).lowercased())"
        let user = try await SignInServer().send("users", ["username": name])
        let member = Member(id: user.id, name: name)
        try await SignInServer().send("users/\(member.id)/set-password", ["password": member.password, "skip_password_check": true])
        return member
    }
    
    func newDeviceSession(name: String) async throws -> DeviceSession {
        let deviceID = String(UUID().uuidString.prefix(8))
        let session = try await SignInServer().send("personal-sessions", ["actor_user_id": id,
                                                                          "human_name": name,
                                                                          "scope": "urn:matrix:client:api:* urn:matrix:client:device:\(deviceID)"])
        guard let accessToken = session.attributes?.accessToken else { throw TestFailure(description: "The sign-in server gives no access token") }
        return DeviceSession(deviceID: deviceID, accessToken: accessToken)
    }
}

/// The administrator's side of the private MAS, which only the tests use. Its client is in `mas.yaml`.
private struct SignInServer {
    struct Resource: Decodable {
        struct Attributes: Decodable {
            let accessToken: String?
        }
        
        let id: String
        let attributes: Attributes?
    }
    
    private struct Answer: Decodable { let data: Resource }
    private struct Token: Decodable { let accessToken: String }
    
    @discardableResult
    func send(_ path: String, _ body: [String: Any]) async throws -> Resource {
        var request = URLRequest(url: TestServer.signIn.appendingPathComponent("api/admin/v1/\(path)"))
        try await request.setValue("Bearer \(token())", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await post(request, as: Answer.self)?.data ?? Resource(id: "", attributes: nil)
    }
    
    private func token() async throws -> String {
        var request = URLRequest(url: TestServer.signIn.appendingPathComponent("oauth2/token"))
        request.setValue("Basic \(Data("01KBSENS0000000000000TEST0:test".utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("grant_type=client_credentials&scope=urn:mas:admin".utf8)
        guard let token = try await post(request, as: Token.self) else { throw TestFailure(description: "The sign-in server doesn't let the tests in") }
        return token.accessToken
    }
    
    /// Returns `nil` for an answer without content.
    private func post<Answer: Decodable>(_ request: URLRequest, as type: Answer.Type) async throws -> Answer? {
        var request = request
        request.httpMethod = "POST"
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard 200..<300 ~= status else {
            throw TestFailure(description: "The sign-in server answers with \(status): \(String(bytes: data, encoding: .utf8) ?? "")")
        }
        guard !data.isEmpty else { return nil }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: data)
    }
}
