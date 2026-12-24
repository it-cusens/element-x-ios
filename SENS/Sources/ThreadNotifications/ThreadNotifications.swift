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
@Observable final class ThreadNotifications {
    /// Nil while it's unknown, and where the choice makes no difference: the server doesn't keep threads quiet, or the member
    /// only wants mentions or has chosen something for the whole room.
    private(set) var isOn: Bool?
    private(set) var isBusy = false
    
    private let threadRootEventID: String
    private let roomID: String
    private let isPrivateChat: Bool
    private let settings: NotificationSettingsProxy
    private let userIndicatorController: UserIndicatorControllerProtocol
    @ObservationIgnored private var changes: AnyCancellable?
    
    init(threadRootEventID: String, roomID: String, isPrivateChat: Bool,
         settings: NotificationSettingsProxy, userIndicatorController: UserIndicatorControllerProtocol) {
        self.threadRootEventID = threadRootEventID
        self.roomID = roomID
        self.isPrivateChat = isPrivateChat
        self.settings = settings
        self.userIndicatorController = userIndicatorController
        
        changes = settings.callbacks.sink { [weak self] _ in
            Task { await self?.refresh() }
        }
    }
    
    convenience init?(_ parameters: ThreadTimelineScreenCoordinatorParameters) {
        // Only the real settings can read and write single rules. Element's protocol for them, and so its mock, can't.
        guard let threadRootEventID = parameters.timelineController.timelineKind.threadRootEventID,
              let settings = parameters.userSession.clientProxy.notificationSettings as? NotificationSettingsProxy else { return nil }
        
        self.init(threadRootEventID: threadRootEventID,
                  roomID: parameters.roomProxy.id,
                  isPrivateChat: parameters.roomProxy.infoPublisher.value.joinedMembersCount <= 2,
                  settings: settings,
                  userIndicatorController: parameters.userIndicatorController)
        Task { [weak self] in await self?.refresh() }
    }
    
    func refresh() async {
        isOn = await rules()?.choice(roomID: roomID, threadRootEventID: threadRootEventID, isPrivateChat: isPrivateChat)
    }
    
    func toggle() async {
        guard let isOn, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        
        do {
            try await settings.notificationSettings.setCustomPushRule(ruleId: PushRules.ruleID(threadRootEventID: threadRootEventID),
                                                                      ruleKind: .underride,
                                                                      actions: isOn ? [] : actions(),
                                                                      conditions: conditions)
            self.isOn = !isOn
            userIndicatorController.submitIndicator(UserIndicator(title: ThreadNotificationsTexts[isOn ? "thread_notifications_off" : "thread_notifications_on"]))
        } catch {
            MXLog.error("[SENS] Can't change the notifications of a thread: \(error)")
            userIndicatorController.submitIndicator(UserIndicator(title: L10n.errorUnknown, icon: \.close))
        }
    }
    
    // MARK: - Private
    
    private func rules() async -> PushRules? {
        do {
            return try await settings.notificationSettings.getRawPushRules().map { try JSONDecoder().decode(PushRules.self, from: Data($0.utf8)) }
        } catch {
            MXLog.error("[SENS] Can't read the push rules: \(error)")
            return nil
        }
    }
    
    /// Replies sound like the member's other messages.
    private func actions() async -> [Action] {
        await rules()?.messagesHaveSound(isPrivateChat: isPrivateChat) == true ? [.notify, .setTweak(value: .sound(value: "default"))] : [.notify]
    }
    
    private var conditions: [PushCondition] {
        [.eventPropertyIs(key: #"content.m\.relates_to.rel_type"#, value: .string(value: "m.thread")),
         .eventPropertyIs(key: #"content.m\.relates_to.event_id"#, value: .string(value: threadRootEventID))]
    }
}

/// The part of an account's push rules that decides about threads.
nonisolated struct PushRules: Decodable {
    private struct Kinds: Decodable {
        let override: [Rule]?
        let room: [Rule]?
        let underride: [Rule]?
    }
    
    private struct Rule: Decodable {
        let id: String
        let enabled: Bool
        let actions: [Action]
        
        var notifies: Bool {
            enabled && actions.contains(.notify)
        }
        
        enum CodingKeys: String, CodingKey {
            case id = "rule_id", enabled, actions
        }
    }
    
    private enum Action: Decodable {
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
    
    /// Whether new replies in this thread notify, or nil where a choice for one thread makes no difference.
    func choice(roomID: String, threadRootEventID: String, isPrivateChat: Bool) -> Bool? {
        // These count before the rule of a thread.
        let isDecidedForRoom = ((global.override ?? []) + (global.room ?? [])).contains { $0.id == roomID && $0.enabled }
        guard !isDecidedForRoom,
              underride("eu.cusens.threads") != nil,
              messages(isPrivateChat: isPrivateChat)?.notifies == true else {
            return nil
        }
        // The server leaves private chats as they were: every reply notifies.
        return underride(Self.ruleID(threadRootEventID: threadRootEventID))?.notifies ?? isPrivateChat
    }
    
    func messagesHaveSound(isPrivateChat: Bool) -> Bool {
        messages(isPrivateChat: isPrivateChat)?.actions.contains(.sound) == true
    }
    
    private func messages(isPrivateChat: Bool) -> Rule? {
        underride(isPrivateChat ? ".m.rule.room_one_to_one" : ".m.rule.message")
    }
    
    private func underride(_ id: String) -> Rule? {
        global.underride?.first { $0.id == id }
    }
}
