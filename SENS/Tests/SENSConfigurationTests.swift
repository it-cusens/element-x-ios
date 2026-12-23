//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct SENSConfigurationTests {
    @Test("The app signs in at SENS")
    func accountProvider() {
        #expect(SENSConfiguration.accountProvider == .managed(serverName: "cusens.eu", baseURL: "https://matrix.cusens.eu"))
        #expect(SENSConfiguration.keyServiceURL == "https://element.cusens.eu/sens-key")
    }
    
    @Test("A test can choose a server on the same computer")
    func server() {
        #expect(SENSConfiguration.testServer(in: ["SENS_TEST_SERVER_PORT": "8448"]) == "https://localhost:8448")
    }
    
    @Test("No other computer can be chosen", arguments: [nil, "", "example.org", "https://example.org", "8448@example.org", "8448.example.org", "8448/", "-1", "65536"])
    func otherServers(value: String?) {
        #expect(SENSConfiguration.testServer(in: value.map { ["SENS_TEST_SERVER_PORT": $0] } ?? [:]) == nil)
    }
}
