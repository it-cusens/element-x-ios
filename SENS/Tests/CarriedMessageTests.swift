//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

/// How a message gets from the plain message box to the editor with formatting.
struct CarriedMessageTests {
    @Test("A text is carried as it is, with its spaces and empty lines")
    func text() {
        let message = CarriedMessage(.init(string: "Salut & bine ai venit <3\n\n\nNe vedem joi "))
        #expect(message.html == "<p>Salut &amp; bine ai venit &lt;3</p><p>&nbsp;</p><p>&nbsp;</p><p>Ne vedem joi </p>")
        #expect(CarriedMessage(.init(string: "Joi la 18:00")).html == "Joi la 18:00")
    }
    
    @Test("Mentions are carried with their address, whatever the name is")
    func mentions() throws {
        let link = try #require(URL(string: "https://matrix.to/#/@ana:example.com"))
        let text = NSMutableAttributedString(string: "Salut ")
        text.append(.init(string: "\u{FFFC}", attributes: [.link: link, .MatrixUserID: "@ana:example.com", .MatrixUserDisplayName: "<b>Ana</b>"]))
        text.append(.init(string: " și "))
        text.append(.init(string: "\u{FFFC}", attributes: [.MatrixAllUsersMention: true]))
        
        let message = CarriedMessage(text)
        #expect(message.html == "Salut <a href=\"https://matrix.to/#/@ana:example.com\">@ana:example.com</a> și @room")
        #expect(message.markdown == "Salut [@ana:example.com](https://matrix.to/#/@ana:example.com) și @room")
        #expect(message.hasArrived(in: "Salut @ana:example.com și @room", mentioning: ["@ana:example.com"]) == true)
        // The words are there, but she wouldn't be notified.
        #expect(message.hasArrived(in: "Salut @ana:example.com și @room", mentioning: []) == false)
    }
    
    @Test("A word that went missing is noticed, changed signs aren't")
    func arrival() {
        let message = CarriedMessage(.init(string: "28. Vino **joi**, scrie la <cineva> 🎉"))
        #expect(message.hasArrived(in: "1. Vino __joi__, scrie la \\<cineva> 🎉", mentioning: []) == true)
        #expect(message.hasArrived(in: "1. Vino __joi__, scrie la  🎉", mentioning: []) == false)
        #expect(message.hasArrived(in: "1. Vino __joi__, scrie la <cineva>", mentioning: []) == false)
        #expect(message.hasArrived(in: "", mentioning: []) == false)
        #expect(CarriedMessage(.init(string: "1 2 3\n---")).hasArrived(in: "", mentioning: []) == false)
        #expect(CarriedMessage(.init(string: " ")).hasArrived(in: "", mentioning: []) == true)
    }
    
    @Test("Only a message with more than lines and mentions keeps the editor with formatting",
          arguments: [("Salut<br /><br />Jos", false), ("<p>Salut</p><p>Jos</p>", false), ("5 &lt; 7", false),
                      ("Salut <a href=\"https://matrix.to/#/@ana:example.com\">Ana</a>", false), ("<a href=\"https://matrix.to/#/%23cluj:example.com\">Cluj</a>", false),
                      ("<a href=\"https://matrix.to/#/!abc:example.com\">Cluj</a>", true), ("<a href=\"https://example.com/?q=https://matrix.to/#/@a\">Drive</a>", true),
                      ("<strong>Joi</strong>", true), ("<ul><li>unu</li></ul>", true), ("<a href=\"https://example.com\">Drive</a>", true)])
    func formatting(html: String, hasFormatting: Bool) {
        #expect(CarriedMessage.hasFormatting(html: html) == hasFormatting)
    }
    
    @Test("Selected words are found again, also when spaces, empty lines or signs are different")
    func selectedWords() {
        func words(_ selected: String, in text: String, carriedTo newText: String) -> String? {
            let range = (text as NSString).range(of: selected)
            return CarriedMessage.place(of: range, in: text, carriedTo: newText).map { (newText as NSString).substring(with: $0) }
        }
        #expect(words("vedem joi", in: "Ne vedem joi 🎉", carriedTo: "Ne vedem joi 🎉") == "vedem joi")
        #expect(words("Ne vedem\n\njoi", in: "Salut\n\nNe vedem\n\njoi", carriedTo: "Salut\n\u{200B}\nNe\u{A0}vedem\n\u{200B}\njoi") == "Ne\u{A0}vedem\n\u{200B}\njoi")
        #expect(words("joi", in: "**Ne vedem** joi", carriedTo: "Ne vedem joi") == "joi")
        // It isn't clear which one it was.
        #expect(words("joi", in: "**joi** sau joi", carriedTo: "joi sau joi") == nil)
        #expect(words("**Ne vedem**", in: "**Ne vedem** joi", carriedTo: "Ne vedem joi") == nil)
        #expect(words(" ", in: "Ne vedem", carriedTo: "Ne vedem") == nil)
    }
    
    @Test("The cursor stays behind the same letter, also when empty lines are different")
    func cursor() {
        func place(_ location: Int, in text: String, carriedTo newText: String) -> Int? {
            CarriedMessage.place(of: NSRange(location: location, length: 0), in: text, carriedTo: newText)?.location
        }
        #expect(place(3, in: "Ne vedem", carriedTo: "Ne\u{A0}vedem") == 3)
        #expect(place(9, in: "Salut,\n\nNe vedem", carriedTo: "Salut,\n\u{200B}\nNe vedem") == 10)
        #expect(place(0, in: "Ne vedem", carriedTo: "Ne vedem") == 0)
        #expect(place(4, in: "Ne     vedem", carriedTo: "Ne vedem") == 3)
        // At the end, or if the signs are gone, the editor puts it at the end by itself.
        #expect(place(8, in: "Ne vedem", carriedTo: "Ne vedem") == nil)
        #expect(place(3, in: "Ne **vedem**", carriedTo: "Ne vedem") == nil)
    }
    
    @Test("Only a mention of everyone notifies the whole room, not an address with the same letters",
          arguments: [("Salut @room", true), ("@room, vino joi", true), ("Scrie la contact@roomservice.ro", false), ("a@room.ro", false), ("Salut", false)])
    func roomMention(text: String, mentionsRoom: Bool) {
        #expect(CarriedMessage.mentionsRoom(text) == mentionsRoom)
    }
}
