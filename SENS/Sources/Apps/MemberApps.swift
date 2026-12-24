//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation
import MatrixRustSDK
import Observation

/// One of SENS's apps, as it's named and drawn on the page that members see after signing in to SENS.
nonisolated struct MemberApp: Decodable, Equatable, Identifiable {
    let id: String
    let name: String
    /// What the app is for, in one line. Can be empty.
    let description: String
    let url: URL
    /// The picture as a `data:` address, so that it needs no request of its own.
    let icon: String?
    
    var iconData: Data? {
        icon?.split(separator: ",").last.flatMap { Data(base64Encoded: String($0)) }
    }
}

/// The apps in the tab. Our server knows which ones it can have, and Authentik which of them the member may open.
@Observable
final class MemberApps {
    enum LoadState { case loading, loaded, failed }
    
    /// Stays as it is when the server can't be asked: an app that the member may no longer open turns them away by itself.
    private(set) var apps: [MemberApp]
    private(set) var loadState: LoadState
    
    private let requests: MemberRequests?
    
    /// - Parameters:
    ///   - client: The signed-in member. Without one, as in previews, nothing asks a server.
    ///   - urlSession: The session for requests to the server.
    init(client: ClientProtocol?, urlSession: URLSession = .shared) {
        requests = client.map { MemberRequests(client: $0, keyServiceURL: SENSConfiguration.keyServiceURL, urlSession: urlSession) }
        apps = []
        loadState = .loading
    }
    
    /// Shows apps without a server.
    init(mock apps: [MemberApp], loadState: LoadState = .loaded) {
        requests = nil
        self.apps = apps
        self.loadState = loadState
    }
    
    func load() async {
        guard let requests else { return }
        if apps.isEmpty { loadState = .loading }
        do {
            apps = try await requests.apps().filter { $0.url.scheme == "https" }
            loadState = .loaded
        } catch {
            guard !Task.isCancelled else { return } // The member has gone to another tab.
            MXLog.warning("[SENS] Couldn't load the apps: \(error)")
            loadState = .failed
        }
    }
}

extension MemberRequests {
    func apps() async throws -> [MemberApp] {
        try await JSONDecoder().decode([MemberApp].self, from: send("GET", keyServiceURL.appending(path: "apps")))
    }
}
