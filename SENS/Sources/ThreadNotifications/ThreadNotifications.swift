//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Combine
import Foundation
import MatrixRustSDK

/// Whether the member gets notifications for new replies in one thread, and the switch for it.
///
/// Our server keeps the replies in threads quiet. Once a member opens a thread or writes in it, it adds a push rule to their
/// account that notifies them about that thread (`thread_notifications.py` in the Infrastructure repository). Members leave a
/// thread when that rule has no actions any more. The server then leaves the rule alone, so reading the thread again changes nothing.
///
/// With "Mentions only", for a room or for everything, threads start switched off. A thread that the member picks there gets a rule
/// that counts before that setting, and before the rules for mentions, so it brings copies of those along.
@Observable final class ThreadNotifications {
    /// Nil while it's unknown, and where the choice makes no difference: the server doesn't keep threads quiet, or the member
    /// muted the room or wants all of its messages.
    private(set) var isOn: Bool?
    private(set) var isBusy = false
    
    private let threadRootEventID: String
    private let roomID: String
    private let userID: String
    private let isPrivateChat: Bool
    private let settings: NotificationSettingsProxy
    // Both ask the server itself: the SDK only knows the rules from the last sync, and can't delete one.
    private let currentPushRules: () async throws -> Data
    private let deleteOverrideRule: (_ ruleID: String) async throws -> Void
    private let userIndicatorController: UserIndicatorControllerProtocol
    @ObservationIgnored private var changes: AnyCancellable?
    
    init(threadRootEventID: String, roomID: String, userID: String, isPrivateChat: Bool,
         settings: NotificationSettingsProxy,
         currentPushRules: @escaping () async throws -> Data, deleteOverrideRule: @escaping (_ ruleID: String) async throws -> Void,
         userIndicatorController: UserIndicatorControllerProtocol) {
        self.threadRootEventID = threadRootEventID
        self.roomID = roomID
        self.userID = userID
        self.isPrivateChat = isPrivateChat
        self.settings = settings
        self.currentPushRules = currentPushRules
        self.deleteOverrideRule = deleteOverrideRule
        self.userIndicatorController = userIndicatorController
        
        changes = settings.callbacks.sink { [weak self] _ in
            Task { await self?.refresh() }
        }
    }
    
    convenience init?(_ parameters: ThreadTimelineScreenCoordinatorParameters) {
        // Only the real settings can read and write single rules. Element's protocol for them, and so its mock, can't.
        guard let threadRootEventID = parameters.timelineController.timelineKind.threadRootEventID,
              let settings = parameters.userSession.clientProxy.notificationSettings as? NotificationSettingsProxy,
              let requests = parameters.userSession.clientProxy.threads.requests else { return nil }
        
        self.init(threadRootEventID: threadRootEventID,
                  roomID: parameters.roomProxy.id,
                  userID: parameters.userSession.clientProxy.userID,
                  isPrivateChat: parameters.roomProxy.infoPublisher.value.joinedMembersCount <= 2,
                  settings: settings,
                  currentPushRules: requests.pushRules,
                  deleteOverrideRule: requests.deleteOverrideRule,
                  userIndicatorController: parameters.userIndicatorController)
        Task { [weak self] in await self?.refresh() }
    }
    
    func refresh() async {
        guard !isBusy else { return } // Only some of the rules are written.
        do {
            isOn = try await settings.notificationSettings.getRawPushRules().flatMap { try choice(in: Data($0.utf8)) }?.isOn
        } catch {
            MXLog.error("[SENS] Can't read the push rules: \(error)")
            isOn = nil
        }
    }
    
    func toggle() async {
        guard let isOn, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        
        do {
            guard let choice = try await choice(in: currentPushRules()) else {
                self.isOn = nil
                return
            }
            if !isOn, choice.isOnlyMentions {
                try await write(.override, actions: choice.actions)
                // The newest rule counts first.
                for mention in choice.mentions {
                    try await write(.override, copyOf: mention.kind, actions: mention.actions)
                }
            } else {
                // Deleted, because without actions it would silence mentions too.
                for ruleID in choice.pickedRuleIDs.reversed() {
                    try await deleteOverrideRule(ruleID)
                }
                if !choice.isOnlyMentions || choice.isFollowed {
                    try await write(.underride, actions: isOn ? [] : choice.actions)
                }
            }
            self.isOn = !isOn
            userIndicatorController.submitIndicator(UserIndicator(title: ThreadNotificationsTexts[isOn ? "thread_notifications_off" : "thread_notifications_on"]))
        } catch {
            MXLog.error("[SENS] Can't change the notifications of a thread: \(error)")
            userIndicatorController.submitIndicator(UserIndicator(title: L10n.errorUnknown, icon: \.close))
        }
    }
    
    // MARK: - Private
    
    private func choice(in rules: Data) throws -> PushRules.Choice? {
        try JSONDecoder().decode(PushRules.self, from: rules)
            .choice(roomID: roomID, threadRootEventID: threadRootEventID, isPrivateChat: isPrivateChat)
    }
    
    private func write(_ ruleKind: RuleKind, copyOf mention: PushRules.Mention? = nil, actions: [Action]) async throws {
        let thread: [PushCondition] = [.eventPropertyIs(key: #"content.m\.relates_to.rel_type"#, value: .string(value: "m.thread")),
                                       .eventPropertyIs(key: #"content.m\.relates_to.event_id"#, value: .string(value: threadRootEventID))]
        // The conditions of the built-in rules.
        let mentions: [PushCondition] = switch mention {
        case .room: [.eventPropertyIs(key: #"content.m\.mentions.room"#, value: .bool(value: true)), .senderNotificationPermission(key: "room")]
        case .user: [.eventPropertyContains(key: #"content.m\.mentions.user_ids"#, value: .string(value: userID))]
        case nil: []
        }
        try await settings.notificationSettings.setCustomPushRule(ruleId: PushRules.ruleID(threadRootEventID: threadRootEventID) + (mention?.rawValue ?? ""),
                                                                  ruleKind: ruleKind,
                                                                  actions: actions,
                                                                  conditions: thread + mentions)
    }
}

extension MemberRequests {
    func pushRules() async throws -> Data {
        try await send("GET", homeserverURL.appending(path: "_matrix/client/v3/pushrules/"))
    }
    
    func deleteOverrideRule(_ ruleID: String) async throws {
        try await send("DELETE", homeserverURL.appending(path: "_matrix/client/v3/pushrules/global/override").appending(component: ruleID))
    }
}

/// The part of an account's push rules that decides about threads.
nonisolated struct PushRules: Decodable {
    struct Choice {
        /// Whether new replies in the thread notify.
        let isOn: Bool
        /// Whether the member only wants mentions, in this room or everywhere.
        let isOnlyMentions: Bool
        /// Whether the rule from the server, or from the bell outside "Mentions only", notifies.
        let isFollowed: Bool
        /// The rules that a thread gets when the member picks it with "Mentions only", in the order in which they count.
        let pickedRuleIDs: [String]
        /// What a reply does. It sounds like the member's other messages.
        let actions: [Action]
        /// The mentions that notify the member, and what they do.
        let mentions: [(kind: Mention, actions: [Action])]
    }
    
    /// The built-in rules for mentions.
    enum Mention: String {
        case room = ".m.rule.is_room_mention"
        case user = ".m.rule.is_user_mention"
    }
    
    private struct Kinds: Decodable {
        let override: [Rule]?
        let room: [Rule]?
        let underride: [Rule]?
    }
    
    private struct Rule: Decodable {
        let id: String
        let enabled: Bool
        let actions: [RuleAction]
        
        var notifies: Bool {
            enabled && actions.contains(.notify)
        }
        
        var sound: [Action] {
            actions.contains(.sound) ? [.setTweak(value: .sound(value: "default"))] : []
        }
        
        enum CodingKeys: String, CodingKey {
            case id = "rule_id", enabled, actions
        }
    }
    
    private enum RuleAction: Decodable {
        case notify, sound, other
        
        private struct Tweak: Decodable {
            let name: String
            
            enum CodingKeys: String, CodingKey {
                case name = "set_tweak"
            }
        }
        
        init(from decoder: Decoder) throws {
            if let name = try? String(from: decoder) {
                self = name == "notify" ? .notify : .other
            } else {
                self = try Tweak(from: decoder).name == "sound" ? .sound : .other
            }
        }
    }
    
    private let global: Kinds
    
    static func ruleID(threadRootEventID: String) -> String {
        "eu.cusens.thread." + threadRootEventID.dropFirst()
    }
    
    /// Nil where a choice for one thread makes no difference.
    func choice(roomID: String, threadRootEventID: String, isPrivateChat: Bool) -> Choice? {
        let underride = global.underride ?? []
        let ruleForRoom = global.room?.first { $0.id == roomID && $0.enabled }
        guard underride.contains(where: { $0.id == "eu.cusens.threads" }),
              let messages = underride.first(where: { $0.id == (isPrivateChat ? ".m.rule.room_one_to_one" : ".m.rule.message") }),
              global.override?.contains(where: { $0.id == roomID && $0.enabled }) != true, // A muted room stays quiet.
              ruleForRoom?.notifies != true else { // With "All messages", every reply notifies.
            return nil
        }
        
        let ruleID = Self.ruleID(threadRootEventID: threadRootEventID)
        let override = global.override ?? []
        let rule = underride.first { $0.id == ruleID }
        let isFollowed = ruleForRoom == nil && rule?.notifies == true
        let isOnlyMentions = ruleForRoom != nil || !messages.notifies
        let mentions = override.compactMap { rule in Mention(rawValue: rule.id).flatMap { rule.notifies ? (kind: $0, rule: rule) : nil } }
        // Off if the connection broke before all of its rules were written. Then the next tap writes them again.
        let isPicked = override.contains { $0.id == ruleID && $0.notifies }
            && mentions.allSatisfy { mention in override.contains { $0.id == ruleID + mention.kind.rawValue } }
        // The server leaves private chats as they were: every reply notifies.
        let isPrivateAsBefore = isPrivateChat && rule == nil && !isOnlyMentions
        return Choice(isOn: isPicked || isFollowed || isPrivateAsBefore,
                      isOnlyMentions: isOnlyMentions,
                      isFollowed: isFollowed,
                      pickedRuleIDs: override.map(\.id).filter { $0.hasPrefix(ruleID) },
                      actions: [.notify] + (messages.notifies ? messages.sound : []),
                      mentions: mentions.map { ($0.kind, [.notify, .setTweak(value: .highlight(value: true))] + $0.rule.sound) })
    }
}
