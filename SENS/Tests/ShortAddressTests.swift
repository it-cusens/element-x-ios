//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Testing

struct ShortAddressTests {
    @Test("Addresses on our server are shortened, everything else stays as it is", arguments: [
        ("@maria.pop:cusens.eu", "maria.pop"),
        ("#general:cusens.eu", "#general"),
        ("@maria.pop:example.org", "@maria.pop:example.org"),
        ("@maria.pop:cusens.eu.example.org", "@maria.pop:cusens.eu.example.org"),
        ("@maria.pop:notcusens.eu", "@maria.pop:notcusens.eu"),
        ("!room:cusens.eu", "!room:cusens.eu"),
        ("maria.pop", "maria.pop")
    ])
    func addresses(address: String, expected: String) {
        #expect(ShortAddress.of(address) == expected)
    }
}
