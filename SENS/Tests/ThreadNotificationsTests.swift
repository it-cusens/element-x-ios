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
    private let rulesOnServer = RulesOnServer()
    
    @Test("The bell follows the rule of the thread", arguments: [
        Case("The member hasn't opened the thread yet", underride: [.quiet, .messages], isOn: false),
        Case("The server follows the thread for the member", underride: [.thread(["notify"]), .quiet, .messages], isOn: true),
        Case("The member left the thread", underride: [.thread([]), .quiet, .messages], isOn: false),
        Case("Every reply in a private chat notifies", underride: [.quiet, .privateMessages, .messages], isPrivateChat: true, isOn: true),
        Case("The member left a thread in a private chat", underride: [.thread([]), .quiet, .privateMessages, .messages], isPrivateChat: true, isOn: false),
        Case("The member only wants mentions in the room", room: [.onlyMentions], underride: [.thread(["notify"]), .quiet, .messages], isOn: false),
        Case("The member picked a thread there", override: [.thread(["notify"])], room: [.onlyMentions], underride: [.quiet, .messages], isOn: true),
        Case("The connection broke while the member picked a thread there", override: [.thread(["notify"]), Rule(".m.rule.is_user_mention")], room: [.onlyMentions], underride: [.quiet, .messages], isOn: false),
        Case("The member only wants mentions in a private chat", room: [.onlyMentions], underride: [.quiet, .privateMessages, .messages], isPrivateChat: true, isOn: false),
        Case("The member only wants mentions everywhere", underride: [.quiet, Rule(".m.rule.message", actions: [])], isOn: false),
        Case("The member only wants mentions in private chats, but left this thread on", underride: [.thread(["notify"]), .quiet, Rule(".m.rule.room_one_to_one", actions: []), .messages], isPrivateChat: true, isOn: true),
        Case("The member switched messages off", underride: [.quiet, Rule(".m.rule.message", isEnabled: false)], isOn: false),
        Case("The room is back to normal after the member picked a thread", override: [.thread(["notify"])], underride: [.quiet, .messages], isOn: true)
    ])
    func choice(testCase: Case) async {
        let notifications = makeThreadNotifications(testCase)
        await notifications.refresh()
        #expect(notifications.isOn == testCase.isOn)
    }
    
    @Test("There's no bell where a choice for one thread makes no difference", arguments: [
        Case("The server doesn't keep threads quiet", underride: [.messages]),
        Case("The member wants all messages of the room", room: [Rule("!room:example.com")], underride: [.thread(["notify"]), .quiet, .messages]),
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
    
    @Test("With \"Mentions only\", a picked thread gets rules that count before that, and loses them again")
    func pickThread() async {
        let sound = ["set_tweak": "sound", "value": "default"]
        let mentions = [Rule(".m.rule.is_user_mention", actions: ["notify", ["set_tweak": "highlight"], sound]),
                        Rule(".m.rule.is_room_mention", actions: ["notify", ["set_tweak": "highlight"]])]
        struct Written {
            let ruleID: String
            let kind: RuleKind
            let actions: [Action]
            let conditions: [PushCondition]
        }
        var written: [Written] = []
        settings.setCustomPushRuleRuleIdRuleKindActionsConditionsClosure = { written.append(Written(ruleID: $0, kind: $1, actions: $2, conditions: $3)) }
        let notifications = makeThreadNotifications(Case(override: mentions, room: [.onlyMentions], underride: [.quiet, .messages]))
        await notifications.refresh()
        #expect(notifications.isOn == false)
        
        await notifications.toggle()
        #expect(notifications.isOn == true)
        // The newest counts first. Without the copies, mentions would come without a sound.
        #expect(written.map(\.ruleID) == ["eu.cusens.thread.root", "eu.cusens.thread.root.m.rule.is_user_mention", "eu.cusens.thread.root.m.rule.is_room_mention"])
        #expect(written.allSatisfy { $0.kind == .override })
        #expect(written.map(\.actions) == [[.notify],
                                           [.notify, .setTweak(value: .highlight(value: true)), .setTweak(value: .sound(value: "default"))],
                                           [.notify, .setTweak(value: .highlight(value: true))]])
        #expect(written.map(\.conditions.count) == [2, 3, 4])
        #expect(rulesOnServer.deletedRuleIDs.isEmpty)
        
        let picked = written.reversed().map { Rule($0.ruleID) }
        rulesOnServer.json = Case(override: picked + mentions, room: [.onlyMentions], underride: [.quiet, .messages]).json
        await notifications.toggle() // At once, so the SDK doesn't know the new rules yet.
        #expect(notifications.isOn == false)
        #expect(rulesOnServer.deletedRuleIDs == written.map(\.ruleID))
        #expect(written.count == 3, "An override rule without actions would silence mentions.")
    }
    
    @Test("A thread that was picked before the room went back to normal can be left too")
    func leavePickedThread() async throws {
        let notifications = makeThreadNotifications(Case(override: [.thread(["notify"])], underride: [.thread(["notify"]), .quiet, .messages]))
        await notifications.refresh()
        #expect(notifications.isOn == true)
        
        await notifications.toggle()
        #expect(notifications.isOn == false)
        #expect(rulesOnServer.deletedRuleIDs == ["eu.cusens.thread.root"])
        let rule = try #require(settings.setCustomPushRuleRuleIdRuleKindActionsConditionsReceivedArguments)
        #expect(rule.ruleKind == .underride)
        #expect(rule.actions == [])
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
        rulesOnServer.json = testCase.json
        return makeThreadNotifications(proxy: NotificationSettingsProxy(notificationSettings: settings), isPrivateChat: testCase.isPrivateChat)
    }
    
    private func makeThreadNotifications(proxy: NotificationSettingsProxy, isPrivateChat: Bool = false) -> ThreadNotifications {
        ThreadNotifications(threadRootEventID: "$root", roomID: "!room:example.com", userID: "@member:example.com", isPrivateChat: isPrivateChat,
                            settings: proxy,
                            currentPushRules: { Data(rulesOnServer.json.utf8) }, deleteOverrideRule: { rulesOnServer.deletedRuleIDs.append($0) },
                            userIndicatorController: userIndicatorController)
    }
    
    private final class RulesOnServer {
        var json = ""
        var deletedRuleIDs: [String] = []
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
        static let onlyMentions = Rule("!room:example.com", actions: [])
        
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
