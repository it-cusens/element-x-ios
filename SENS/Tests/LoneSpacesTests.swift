//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Testing

/// What happens to a space that the editor with formatting wouldn't show. "~" is the space that doesn't break, "_" the one for lines.
struct LoneSpacesTests {
    @Test("A lone space goes out of its format, in a line or a point it becomes another space",
          arguments: [("Hello<strong>~</strong>", "Hello "), ("Hello<strong><em>~</em></strong>", "Hello "), ("Hello<strong>~</strong>world", "Hello world"),
                      ("a~~b<u>~</u>", "a  b "), ("Hello<br />~", "Hello<br />_"), ("Hello<br /><strong>~</strong><br />world", "Hello<br />_<br />world"),
                      ("<strong>~</strong>", "_"), ("~", "_"), ("<ul><li>a</li><li>~</li></ul>", "<ul><li>a</li><li>_</li></ul>"), ("a<ul><li>b</li></ul>~", "a<ul><li>b</li></ul>_"),
                      ("<blockquote>~</blockquote>", "<blockquote><p>_</p></blockquote>"),
                      ("<pre><code>a~</code></pre>b<u>~</u>", "<pre><code>a~</code></pre>b ")])
    func placed(html: String, expected: String) {
        #expect(LoneSpaces.placed(in: html.withSpaces) == expected.withSpaces)
        #expect(LoneSpaces.placed(in: expected.withSpaces) == nil)
    }
    
    @Test("Everything else stays as it is",
          arguments: ["", "Hello~", "Hello<br />", "Hello<br />~world", "Hello<strong>~world</strong>", "<strong>a</strong> <em>b</em>", "a~~b", "<ul><li></li></ul>",
                      "<strong>~~a</strong>", "<pre><code>~</code></pre>", "<pre><code>a~</code></pre>"])
    func unchanged(html: String) {
        #expect(LoneSpaces.placed(in: html.withSpaces) == nil)
    }
    
    @Test("Empty lines beside a list stay")
    func emptyLines() {
        #expect(LoneSpaces.placed(in: "a<br /><ul><li>b</li></ul><br />c<u>~</u>".withSpaces) == "a<br /><br /><ul><li>b</li></ul><br /><br />c ")
    }
}

private extension String {
    var withSpaces: String {
        replacingOccurrences(of: "~", with: "\u{A0}").replacingOccurrences(of: "_", with: "\u{2005}")
    }
}
