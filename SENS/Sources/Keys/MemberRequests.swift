//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// What the key service knows about the member.
struct KeyServiceState: Decodable, Equatable {
    let optedOut: Bool
    let keyId: String?
    let makeDefault: Bool
    let isDefault: Bool
}

/// The key as the key service hands it out and takes it.
struct StoredKey: Codable, Equatable {
    let keyId: String
    let recoveryKey: String
}

/// One line of the key's history.
struct KeyUse: Decodable, Equatable {
    let at: Date
    let action: String
}

enum KeyChoice: String {
    case optOut = "opt_out"
    case optIn = "opt_in"
    /// The member lost a recovery key of their own.
    case makeDefault = "make_default"
}

/// Requests to the homeserver and the key service, signed in with the member's own session.
///
/// They read account data from the server on purpose. The SDK answers from its saved copy,
/// which can miss a key that the member made a minute ago in another app.
struct MemberRequests {
    enum Failure: Error { case unexpectedAnswer, status(Int) }
    
    let client: ClientProtocol
    let keyServiceURL: URL
    var urlSession = URLSession.shared
    
    // MARK: - Key service
    
    func state() async throws -> KeyServiceState {
        try await JSONDecoder().decode(KeyServiceState.self, from: send("GET", keyServiceURL.appending(path: "state")))
    }
    
    /// Hands out the stored key. The member gets an e-mail about it.
    func openStoredKey() async throws -> StoredKey {
        try await JSONDecoder().decode(StoredKey.self, from: send("POST", keyServiceURL.appending(path: "open")))
    }
    
    func store(_ key: StoredKey, isDefault: Bool) async throws {
        try await send("PUT", keyServiceURL, body: ["keyId": key.keyId, "recoveryKey": key.recoveryKey, "isDefault": isDefault])
    }
    
    func setIsDefault(_ isDefault: Bool) async throws {
        try await send("POST", keyServiceURL.appending(path: "default"), body: ["isDefault": isDefault])
    }
    
    /// The key for the member to see. This too sends an e-mail.
    func showStoredKey() async throws -> String {
        struct ShownKey: Decodable { let recoveryKey: String }
        return try await JSONDecoder().decode(ShownKey.self, from: send("POST", keyServiceURL.appending(path: "show"))).recoveryKey
    }
    
    func uses() async throws -> [KeyUse] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try await decoder.decode([KeyUse].self, from: send("GET", keyServiceURL.appending(path: "uses")))
    }
    
    func choose(_ choice: KeyChoice) async throws {
        try await send("POST", keyServiceURL.appending(path: "choice"), body: ["choice": choice.rawValue])
    }
    
    // MARK: - Homeserver
    
    func accountData(_ type: String) async throws -> [String: Any] {
        do {
            let data = try await send("GET", accountDataURL(type))
            guard let content = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.unexpectedAnswer }
            return content
        } catch Failure.status(404) {
            return [:]
        }
    }
    
    func setAccountData(_ type: String, _ content: [String: Any]) async throws {
        try await send("PUT", accountDataURL(type), body: content)
    }
    
    /// The current key backup as JSON, the form in which the SDK takes it.
    func keyBackup() async throws -> String {
        try await String(decoding: send("GET", homeserverURL.appending(path: "_matrix/client/v3/room_keys/version")), as: UTF8.self)
    }
    
    // MARK: - Private
    
    var homeserverURL: URL {
        get throws {
            guard let url = try URL(string: client.session().homeserverUrl) else { throw Failure.unexpectedAnswer }
            return url
        }
    }
    
    private func accountDataURL(_ type: String) throws -> URL {
        try homeserverURL.appending(path: "_matrix/client/v3/user/\(client.userId())/account_data/\(type)")
    }
    
    @discardableResult
    func send(_ method: String, _ url: URL, body: [String: Any]? = nil) async throws -> Data {
        try await answer(to: method, url, body: body).0
    }
    
    /// - Parameters:
    ///   - method: The HTTP method.
    ///   - url: The address to ask.
    ///   - body: What to send along as JSON.
    ///   - returnsNotFound: Whether the caller wants to look at an answer with the status 404 itself.
    func answer(to method: String, _ url: URL, body: [String: Any]? = nil, returnsNotFound: Bool = false) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = method
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        
        var (data, response) = try await answer(to: request)
        if response.statusCode == 401 {
            _ = try await client.encryption().backupExistsOnServer() // Makes the SDK renew the token, which lives for minutes.
            (data, response) = try await answer(to: request)
        }
        guard 200..<300 ~= response.statusCode || (returnsNotFound && response.statusCode == 404) else { throw Failure.status(response.statusCode) }
        return (data, response)
    }
    
    private func answer(to request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var request = request
        try request.setValue("Bearer \(client.session().accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await urlSession.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw Failure.unexpectedAnswer }
        return (data, response)
    }
}
