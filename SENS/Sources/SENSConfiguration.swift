//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// The addresses of SENS's services.
enum SENSConfiguration {
    nonisolated static let serverName = "cusens.eu"
    static let accountProvider = testServer.map { AccountProvider.managed(serverName: "sens.test", baseURL: $0, canUseServerName: false) }
        ?? .managed(serverName: serverName, baseURL: "https://matrix.cusens.eu")
    static let elementWebHost = "element.cusens.eu"
    static let keyServiceURL: URL = testServer?.appending(path: "sens-key") ?? "https://element.cusens.eu/sens-key"
    /// Not running yet. Notifications start to work once it is.
    static let pushGatewayURL: URL = "https://push.cusens.eu"
    
    static let meetURL: URL = "https://meet.cusens.eu"
    static let websiteURL: URL = "https://cusens.eu"
    /// The page with all of SENS's apps that members see after signing in.
    static let appsPageURL: URL = "https://authentik.cusens.eu/if/user/"
    static let privacyURL: URL = "https://cusens.eu/politica-confidentialitate"
    static let logoURL: URL = "https://cms.cusens.eu/uploads/logo_green_1280_a0452827f0.png"
    static let guideURL: URL = "https://docs.cusens.eu/s/3607fa6e-37ae-4989-a7a3-ef9eacfad522/doc/2-intra-pe-element-4aGmdDfYVj"
    static let lockedOutGuideURL: URL = "https://docs.cusens.eu/s/3607fa6e-37ae-4989-a7a3-ef9eacfad522/doc/daca-te-blochezi-eTdPn9DQRo"
    /// What to do when the app asks to confirm that it's you, in "Dacă te blochezi".
    static let confirmGuideURL: URL = "https://docs.cusens.eu/s/3607fa6e-37ae-4989-a7a3-ef9eacfad522/doc/daca-te-blochezi-eTdPn9DQRo#h-element-imi-cere-identitatea-sau-cheia"
    /// What the app's serious-sounding messages mean, in "2. Intră pe Element".
    static let messagesGuideURL: URL = "https://docs.cusens.eu/s/3607fa6e-37ae-4989-a7a3-ef9eacfad522/doc/2-intra-pe-element-4aGmdDfYVj#h-mesaje-pe-care-e-bine-sa-le-recunosti"
    static let helpAddress = "it@cusens.eu"
    /// The room that every member is in, and the bot that writes down there who holds which office.
    static let generalRoom = "#general:\(serverName)"
    /// The space SENS General, which every member is in too.
    nonisolated static let generalSpace = "#sens-general:\(serverName)"
    nonisolated static let rolesWriter = "@bot-it:\(serverName)"
    
    /// Our own scheme, because an `https` address would need Apple's paid programme for every test build.
    /// The login server accepts it as long as it starts with our domain backwards.
    static var signInRedirectURL: URL {
        // swiftlint:disable:next force_unwrapping
        URL(string: "\(InfoPlistReader.main.bundleIdentifier):/")!
    }
    
    /// The private copy of our server that `SENS/Tests/WholeApp` signs in to instead.
    private static let testServer = testServer(in: ProcessInfo.processInfo.environment)
    
    static func testServer(in environment: [String: String]) -> URL? {
        #if DEBUG
        // A port and no address: the builds on our own iPhones are debug builds too, and must never sign in anywhere else.
        environment["SENS_TEST_SERVER_PORT"].flatMap(UInt16.init).flatMap { URL(string: "https://localhost:\($0)") }
        #else
        nil
        #endif
    }
}
