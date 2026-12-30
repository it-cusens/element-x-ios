//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
@testable import ElementX
import Foundation
import Kingfisher
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing
import WysiwygComposer

struct GifsLinkTests {
    private static let address = "https://media1.giphy.com/media/v1.Y2lk/abc123/giphy-downsized.gif?cid=1&ep=v1_gifs_search&rid=giphy-downsized.gif&ct=g"
    
    @Test("A message with a GIF holds GIPHY's own address and the size, and is read back the same")
    func message() throws {
        let gif = try #require(GIFLink(address: Self.address, size: CGSize(width: 480, height: 270)))
        
        #expect(gif.message == Self.address + "#480x270")
        #expect(GIFLink(message: gif.message) == gif)
        #expect(GIFLink(message: gif.message)?.url.absoluteString == Self.address)
    }
    
    @Test("Notifications, lists and other apps say GIF and not the address")
    func otherApps() throws {
        let gif = try #require(GIFLink(address: Self.address, size: CGSize(width: 480, height: 270)))
        
        let text = try #require(AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock).fromHTML(gif.html))
        #expect(String(text.characters) == "GIF")
        #expect(text.runs.compactMap(\.link).first?.absoluteString == gif.message)
    }
    
    @Test("A link that someone pastes plays too", arguments: [
        "https://media.giphy.com/media/abc123/giphy.gif",
        "https://i.giphy.com/abc123.gif",
        "https://media4.giphy.com/media/abc123/200w.gif\n"
    ])
    func pasted(message: String) {
        let gif = GIFLink(message: message)
        #expect(gif != nil)
        #expect(gif?.size == nil)
    }
    
    @Test("Anything else stays a text, and no phone loads it", arguments: [
        "",
        "GIF",
        "Uite: https://media1.giphy.com/media/abc123/giphy.gif",
        "https://media1.giphy.com/media/abc123/giphy.gif și restul",
        "https://media1.giphy.com/media/abc123/giphy.gif https://media1.giphy.com/media/abc123/giphy.gif",
        "http://media1.giphy.com/media/abc123/giphy.gif",
        "https://giphy.com/gifs/abc123",
        "https://media1.giphy.com/media/abc123/giphy.mp4",
        "https://media1.giphy.com.example.com/media/abc123/giphy.gif",
        "https://example.com/media1.giphy.com/giphy.gif",
        "https://mediaXgiphy.com/abc123.gif",
        "https://evil.giphy.com/abc123.gif",
        "https://media1.giphy.com@example.com/abc123.gif",
        "https://ana@media1.giphy.com/abc123.gif",
        "https://media1.giphy.com:8443/abc123.gif",
        "https://example.com/?https://media1.giphy.com/abc123.gif",
        "https://media1.giphy.com/" + String(repeating: "a", count: 1000) + ".gif"
    ])
    func otherMessages(message: String) {
        #expect(GIFLink(message: message) == nil)
    }
    
    @Test("A size that makes no sense is left out, the GIF still plays", arguments: [
        "", "x", "480", "480x", "480x0", "-480x270", "480x270x1", "99999x99999", "4000x1", "1x4000", "top"
    ])
    func wrongSizes(size: String) {
        let gif = GIFLink(message: "https://media1.giphy.com/media/abc123/giphy.gif#\(size)")
        #expect(gif != nil)
        #expect(gif?.size == nil)
    }
}

/// Runs against a stand-in for GIPHY.
struct GifsSearchTests {
    private let search: GIFSearch
    
    init() throws {
        GiphyServer.reset()
        search = try GIFSearch(giphy: #require(Giphy(key: "key", urlSession: GiphyServer.urlSession)))
    }
    
    @Test("Without a key there's no search", arguments: [nil, ""])
    func noKey(key: String?) {
        #expect(Giphy(key: key) == nil)
    }
    
    @Test("The list starts with popular GIFs, and typing alone asks GIPHY nothing")
    func popular() async {
        #expect(search.results == .loading)
        
        GiphyServer.answer = (200, Self.answer(["one", "two"]))
        await search.load()
        
        #expect(pictures.map(\.id) == ["one", "two"])
        #expect(pictures.first?.description == "A cat claps")
        #expect(pictures.first?.preview.url.lastPathComponent == "200w.gif")
        #expect(pictures.first?.preview.size == CGSize(width: 200, height: 113))
        #expect(pictures.first?.gif.message == "https://media1.giphy.com/media/one/giphy-downsized.gif?cid=1&ct=g#480x270")
        #expect(GiphyServer.requests.map { $0.url?.path() } == ["/v1/gifs/trending"])
        
        let request = search.request
        search.text = "bra"
        search.text = "bravo"
        #expect(search.request == request)
    }
    
    @Test("A search sends the words, the key and the language, and nothing about the member")
    func words() async throws {
        GiphyServer.answer = (200, Self.answer(["one"]))
        search.text = "  bravo echipă & co "
        search.search()
        await search.load()
        
        let request = try #require(GiphyServer.requests.first)
        let query = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems })
        #expect(request.url?.host() == "api.giphy.com")
        #expect(request.url?.path() == "/v1/gifs/search")
        #expect(query.map(\.name) == ["api_key", "limit", "rating", "q", "lang"])
        #expect(query.first { $0.name == "q" }?.value == "bravo echipă & co")
        #expect(query.first { $0.name == "rating" }?.value == "g")
        #expect(query.first { $0.name == "lang" }?.value?.count == 2)
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
    }
    
    @Test("The same words aren't searched twice, and an empty field shows the popular GIFs again without a request")
    func fewRequests() async {
        GiphyServer.answer = (200, Self.answer(["popular"]))
        await search.load()
        
        GiphyServer.answer = (200, Self.answer(["found"]))
        search.text = "bravo"
        search.search()
        await search.load()
        #expect(pictures.map(\.id) == ["found"])
        
        let request = search.request
        search.search()
        #expect(search.request == request)
        
        search.text = ""
        #expect(search.request != request)
        await search.load()
        #expect(pictures.map(\.id) == ["popular"])
        #expect(GiphyServer.requests.count == 2)
    }
    
    @Test("The member learns why there are no GIFs, and can try the same words again", arguments: [(429, Giphy.Failure.tooManySearches), (403, .noAnswer), (500, .noAnswer)])
    func failures(status: Int, failure: Giphy.Failure) async {
        GiphyServer.answer = (status, "{}")
        search.text = "bravo"
        search.search()
        await search.load()
        #expect(search.results == .failed(failure))
        
        let request = search.request
        search.tryAgain()
        #expect(search.request != request)
        #expect(search.request.words == "bravo")
        
        GiphyServer.answer = (200, Self.answer(["one"]))
        await search.load()
        #expect(pictures.count == 1)
    }
    
    @Test("Only GIFs that a message can hold are shown, each one once")
    func incomplete() async {
        GiphyServer.answer = (200, """
        {"data": [
          \(Self.item("one")),
          \(Self.item("one")),
          {"id": "two", "images": {}},
          {"id": "three", "images": {"fixed_width": {}, "downsized": {}}},
          \(Self.item("four").replacing("media1.giphy.com", with: "example.com")),
          {"id": "five", "title": " ", "images": {"fixed_width": \(Self.image("five", "200w.gif", 200, 200)), "downsized": \(Self.image("five", "giphy.gif", 200, 200))}}
        ]}
        """)
        await search.load()
        
        #expect(pictures.map(\.id) == ["one", "five"])
        #expect(pictures.last?.description == "GIF")
    }
    
    @Test("Pictures are taken only up to 10 MB", arguments: [(2_000_000, true), (10_000_001, false), (-1, false)])
    func largePictures(bytes: Int, isTaken: Bool) async throws {
        let response = try #require(URLResponse(url: "https://media1.giphy.com/media/one/giphy.gif", mimeType: "image/gif", expectedContentLength: bytes, textEncodingName: nil))
        let answer = await GIFSizeLimit().imageDownloader(ImageDownloader(name: "test"), didReceive: response)
        #expect(answer == (isTaken ? .allow : .cancel))
    }
    
    // MARK: - Helpers
    
    private var pictures: [Giphy.Picture] {
        guard case .found(let pictures) = search.results else { return [] }
        return pictures
    }
    
    private static func answer(_ ids: [String]) -> String {
        #"{"data": [\#(ids.map(item).joined(separator: ","))], "meta": {"status": 200}}"#
    }
    
    private static func item(_ id: String) -> String {
        """
        {"id": "\(id)", "title": "Clap GIF", "alt_text": "A cat claps",
         "images": {"fixed_width": \(image(id, "200w.gif", 200, 113)), "downsized": \(image(id, "giphy-downsized.gif", 480, 270))}}
        """
    }
    
    private static func image(_ id: String, _ name: String, _ width: Int, _ height: Int) -> String {
        #"{"url": "https://media1.giphy.com/media/\#(id)/\#(name)?cid=1&ct=g", "width": "\#(width)", "height": "\#(height)", "size": "1000"}"#
    }
}

/// The places in Element's code where a text becomes a GIF.
struct GifsInTimelineTests {
    private let ownUserID = "@me:example.com"
    private let gif: GIFLink
    
    init() throws {
        gif = try #require(GIFLink(address: "https://media1.giphy.com/media/one/giphy.gif?cid=1&ct=g", size: CGSize(width: 480, height: 270)))
    }
    
    @Test("The button sends the GIF as a message, or as the answer to a message", arguments: [false, true])
    func send(isAnswer: Bool) {
        let mode: ComposerMode = isAnswer ? .reply(eventID: "$1", replyDetails: .loading(eventID: "$1"), isThread: false) : .default
        let composer = ComposerToolbarViewModel(roomProxy: JoinedRoomProxyMock(.init()),
                                                wysiwygViewModel: WysiwygComposerViewModel(),
                                                completionSuggestionService: CompletionSuggestionServiceMock(configuration: .init()),
                                                mediaProvider: MediaProviderMock(.init()),
                                                mentionDisplayHelper: ComposerMentionDisplayHelper.mock,
                                                userSettings: .mock(),
                                                analyticsService: AnalyticsServiceMock(.init()),
                                                composerDraftService: ComposerDraftServiceMock(.init()))
        composer.process(timelineAction: .setMode(mode: mode))
        
        var sent: [ComposerToolbarViewModelAction] = []
        let cancellable = composer.actions.sink { action in
            if case .sendMessage = action { sent.append(action) }
        }
        defer { cancellable.cancel() }
        composer.context.send(viewAction: .sendGIF(gif))
        
        #expect(sent.count == 1)
        guard case .sendMessage(let text, let html, let sentMode, _) = sent.first else { return }
        #expect(text == gif.message)
        #expect(html == gif.html)
        #expect(sentMode == mode)
    }
    
    @Test("A GIF can't be edited, because its text is only an address")
    func timelineItem() throws {
        let item = try #require(makeItem(body: gif.message, html: gif.html) as? TextRoomTimelineItem)
        #expect(item.content.gif == gif)
        #expect(item.isGIF)
        #expect(!item.isEditable)
        #expect(item.timelineMenuDescription == "GIF")
        
        let text = try #require(makeItem(body: "Salut", html: nil) as? TextRoomTimelineItem)
        #expect(!text.isGIF)
        #expect(text.isEditable)
        #expect(text.timelineMenuDescription == "Salut")
    }
    
    @Test("The conversation list and notifications say GIF", arguments: [RoomMessageEventStringBuilder.Style.plain, .senderPrefixed])
    func conversationList(style: RoomMessageEventStringBuilder.Style) {
        let builder = RoomMessageEventStringBuilder(attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock), style: style)
        let text = builder.buildAttributedString(for: messageType(body: gif.message, html: gif.html), senderDisplayName: "Ana", isOutgoing: false)
        #expect(String(text.characters) == (style == .plain ? "GIF" : "Ana: GIF"))
    }
    
    // MARK: - Helpers
    
    private func messageType(body: String, html: String?) -> MessageType {
        .text(content: .init(body: body, formatted: html.map { .init(format: .html, body: $0) }))
    }
    
    private func makeItem(body: String, html: String?) -> RoomTimelineItemProtocol? {
        let kind = MsgLikeKind.message(content: .init(msgType: messageType(body: body, html: html), body: body, isEdited: false, mentions: nil))
        let item = EventTimelineItem(configuration: .init(eventID: "$gif",
                                                          sender: ownUserID,
                                                          isOwn: true,
                                                          isEditable: true,
                                                          content: .msgLike(content: .init(kind: kind, inReplyTo: nil, threadRoot: nil, threadSummary: nil))))
        let factory = RoomTimelineItemFactory(userID: ownUserID,
                                              attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock),
                                              stateEventStringBuilder: RoomStateEventStringBuilder(userID: ownUserID))
        return factory.buildTimelineItem(for: .init(item: item, uniqueID: .init("0")), isDM: false)
    }
}

private final nonisolated class GiphyServer: URLProtocol {
    nonisolated(unsafe) static var answer = (200, "")
    nonisolated(unsafe) static var requests: [URLRequest] = []
    
    static var urlSession: URLSession {
        let configuration = URLSessionConfiguration.giphy
        configuration.protocolClasses = [GiphyServer.self]
        return URLSession(configuration: configuration)
    }
    
    static func reset() {
        answer = (200, "")
        requests = []
    }
    
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { }
    
    override func startLoading() {
        Self.requests.append(request)
        guard let url = request.url else { return }
        // swiftlint:disable:next force_unwrapping
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: Self.answer.0, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.answer.1.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
