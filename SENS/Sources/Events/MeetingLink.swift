//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

/// The web address of an online meeting.
nonisolated enum MeetingLink {
    static let longest = 500
    
    /// Finds the address in what a member typed or pasted: with or without "https://", or in the middle of an invitation.
    static func find(in text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = if let start = text.range(of: "https://", options: .caseInsensitive)?.lowerBound {
            String(text[start...].prefix { !$0.isWhitespace && !"<>\"”".contains($0) })
        } else {
            "https://\(text)"
        }
        return read(address.trimmingCharacters(in: .init(charactersIn: ".,;:!?)")))
    }
    
    /// Reads a complete address of one page, since the front page of Meet or Zoom isn't a meeting. Only encrypted ones, and none that
    /// looks like another one ("https://meet.example.com@evil.example").
    static func read(_ address: String) -> URL? {
        guard let url = URL(string: address), url.absoluteString.count <= longest, url.scheme?.lowercased() == "https", url.user() == nil,
              let host = url.host(), host.contains("."), !host.contains("%"),
              url.path().count > 1 || url.query() != nil else { return nil }
        return url
    }
}
