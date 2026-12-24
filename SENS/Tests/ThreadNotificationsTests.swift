//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

@testable import ElementX
import Foundation
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing

struct ThreadNotificationsTests {
    private let settings = NotificationSettingsSDKMock()
    private let userIndicatorController = UserIndicatorControllerMock()
    
    @Test("The bell follows the rule of the thread", arguments: [
        Case("The member hasn't opened the thread yet", underride: [.quiet, .messages], isOn: false),
        Case("The server follows the thread for the member", underride: [.thread(["notify"]), .quiet, .messages], isOn: true),
        Case("The member left the thread", underride: [.thread([]), .quiet, .messages], isOn: false),
        Case("Every reply in a private chat notifies", underride: [.quiet, .privateMessages, .messages], isPrivateChat: true, isOn: true),
        Case("The member left a thread in a private chat", underride: [.thread([]), .quiet, .privateMessages, .messages], isPrivateChat: true, isOn: false)
    ])
    func choice(testCase: Case) async {
        let notifications = makeThreadNotifications(testCase)
        await notifications.refresh()
        #expect(notifications.isOn == testCase.isOn)
    }
    
    @Test("There's no bell where a choice for one thread makes no difference", arguments: [
        Case("The server doesn't keep threads quiet", underride: [.messages]),
        Case("The member only wants mentions", underride: [.thread(["notify"]), .quiet, Rule(".m.rule.message", actions: [])]),
        Case("The member switched messages off", underride: [.thread(["notify"]), .quiet, Rule(".m.rule.message", isEnabled: false)]),
        Case("The member chose something for the room", room: [Rule("!room:example.com")], underride: [.thread(["notify"]), .quiet, .messages]),
        Case("The member muted the room", override: [Rule("!room:example.com", actions: [])], underride: [.thread(["notify"]), .quiet, .messages])
    ])
    func noChoice(testCase: Case) async {
        let notifications = makeThreadNotifications(testCase)
        await notifications.refresh()
        #expect(notifications.isOn == nil)
    }
    
    @Test("Leaving a thread empties its rule, and following it again brings the notifications back")
    func toggle() async throws {
        let notifications = makeThreadNotifications(Case(underride: [.thread(["notify"]), .quiet, .messages]))
        await notifications.refresh()
        #expect(notifications.isOn == true)
        
        await notifications.toggle()
        #expect(notifications.isOn == false)
        var rule = try #require(settings.setCustomPushRuleRuleIdRuleKindActionsConditionsReceivedArguments)
        #expect(rule.ruleId == "eu.cusens.thread.root")
        #expect(rule.ruleKind == .underride)
        #expect(rule.actions == [])
        #expect(rule.conditions == [.eventPropertyIs(key: #"content.m\.relates_to.rel_type"#, value: .string(value: "m.thread")),
                                    .eventPropertyIs(key: #"content.m\.relates_to.event_id"#, value: .string(value: "$root"))])
        
        await notifications.toggle()
        #expect(notifications.isOn == true)
        rule = try #require(settings.setCustomPushRuleRuleIdRuleKindActionsConditionsReceivedArguments)
        #expect(rule.actions == [.notify])
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 2)
    }
    
    @Test("Replies have a sound when the member's messages do")
    func sound() async throws {
        let notifications = makeThreadNotifications(Case(underride: [.quiet, Rule(".m.rule.message", actions: ["notify", ["set_tweak": "sound", "value": "default"]])]))
        await notifications.refresh()
        #expect(notifications.isOn == false)
        
        await notifications.toggle()
        let rule = try #require(settings.setCustomPushRuleRuleIdRuleKindActionsConditionsReceivedArguments)
        #expect(rule.actions == [.notify, .setTweak(value: .sound(value: "default"))])
    }
    
    @Test("A change that the server doesn't take doesn't show")
    func failure() async {
        let notifications = makeThreadNotifications(Case(underride: [.thread(["notify"]), .quiet, .messages]))
        settings.setCustomPushRuleRuleIdRuleKindActionsConditionsThrowableError = NotificationSettingsError.Generic(msg: "")
        await notifications.refresh()
        #expect(notifications.isOn == true)
        
        await notifications.toggle()
        #expect(notifications.isOn == true)
        #expect(!notifications.isBusy)
        #expect(userIndicatorController.submitIndicatorDelayReceivedArguments?.indicator.title == L10n.errorUnknown)
    }
    
    @Test("The bell rings as soon as the server follows the thread, a moment after the member opened it")
    func openedThread() async throws {
        settings.getRawPushRulesReturnValue = Case(underride: [.quiet, .messages]).json
        let proxy = NotificationSettingsProxy(notificationSettings: settings)
        let notifications = makeThreadNotifications(proxy: proxy)
        await notifications.refresh()
        #expect(notifications.isOn == false)
        
        let deferred = deferFulfillment(notifications.observe(\.isOn)) { $0 == true }
        settings.getRawPushRulesReturnValue = Case(underride: [.thread(["notify"]), .quiet, .messages]).json
        proxy.settingsDidChange()
        try await deferred.fulfill()
    }
    
    // MARK: - Helpers
    
    private func makeThreadNotifications(_ testCase: Case) -> ThreadNotifications {
        settings.getRawPushRulesReturnValue = testCase.json
        return makeThreadNotifications(proxy: NotificationSettingsProxy(notificationSettings: settings), isPrivateChat: testCase.isPrivateChat)
    }
    
    private func makeThreadNotifications(proxy: NotificationSettingsProxy, isPrivateChat: Bool = false) -> ThreadNotifications {
        ThreadNotifications(threadRootEventID: "$root", roomID: "!room:example.com", isPrivateChat: isPrivateChat,
                            settings: proxy, userIndicatorController: userIndicatorController)
    }
    
    /// Push rules as the server sends them.
    nonisolated struct Case: CustomTestStringConvertible {
        let testDescription: String
        let isPrivateChat: Bool
        let isOn: Bool?
        let json: String
        
        init(_ description: String = "", override: [Rule] = [], room: [Rule] = [], underride: [Rule] = [], isPrivateChat: Bool = false, isOn: Bool? = nil) {
            testDescription = description
            self.isPrivateChat = isPrivateChat
            self.isOn = isOn
            let rules = ["override": override, "room": room, "underride": underride].mapValues { $0.map(\.json).joined(separator: ",") }
            json = #"{"global":{"# + rules.map { #""\#($0)":[\#($1)]"# }.joined(separator: ",") + "}}"
        }
    }
    
    nonisolated struct Rule {
        static let quiet = Rule("eu.cusens.threads", actions: [])
        static let messages = Rule(".m.rule.message")
        static let privateMessages = Rule(".m.rule.room_one_to_one")
        
        static func thread(_ actions: [Any]) -> Rule {
            Rule("eu.cusens.thread.root", actions: actions)
        }
        
        let json: String
        
        init(_ id: String, isEnabled: Bool = true, actions: [Any] = ["notify"]) {
            let rule: [String: Any] = ["rule_id": id, "default": id.hasPrefix("."), "enabled": isEnabled, "actions": actions]
            json = String(decoding: (try? JSONSerialization.data(withJSONObject: rule)) ?? Data(), as: UTF8.self)
        }
    }
}
