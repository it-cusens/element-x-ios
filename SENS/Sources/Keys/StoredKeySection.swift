//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import LocalAuthentication
import SwiftUI

/// The part of the settings about the key that SENS keeps: what it does, the key itself, its history and the opt-out.
struct StoredKeySection: View {
    let settings: StoredKeySettings
    @Binding var isAskingToOptOut: Bool
    
    var body: some View {
        switch settings.status {
        case .loading:
            Section {
                ListRow(label: .plain(title: L10n.commonLoading), details: .isWaiting(true), kind: .label)
            }
        case .unreachable:
            EmptyView()
        case .notYet, .kept, .optedOut:
            choice
            if case .kept(let isMain) = settings.status {
                key(isMain: isMain)
            }
            if !settings.uses.isEmpty {
                history
            }
        }
    }
    
    private var choice: some View {
        Section {
            ListRow(label: .plain(title: Texts["stored_key_toggle"], description: Texts["stored_key_toggle_note"]),
                    details: .isWaiting(settings.isBusy),
                    kind: .toggle(isKept))
                .disabled(settings.isBusy)
        } footer: {
            Text(footer)
                .compoundListSectionFooter()
        }
    }
    
    private var isKept: Binding<Bool> {
        Binding {
            settings.status != .optedOut
        } set: { isKept in
            if isKept {
                Task { await settings.choose(.optIn) }
            } else {
                isAskingToOptOut = true
            }
        }
    }
    
    private var footer: String {
        switch settings.status {
        case .optedOut: Texts["stored_key_opted_out"]
        case .notYet: Texts["stored_key_not_yet"]
        default: Texts["stored_key_access"]
        }
    }
    
    private func key(isMain: Bool) -> some View {
        Section {
            if !isMain {
                ListRow(label: .action(title: Texts["stored_key_lost_own"], icon: \.key),
                        kind: .button { Task { await settings.choose(.makeDefault) } })
                    .disabled(settings.isBusy)
            } else if let recoveryKey = settings.recoveryKey {
                ListRow(kind: .custom {
                    Text(recoveryKey)
                        .font(.compound.bodyLG.monospaced())
                        .foregroundStyle(.compound.textPrimary)
                        .privacySensitive()
                        .padding(.horizontal, ListRowPadding.horizontal)
                        .padding(.vertical, ListRowPadding.vertical)
                })
                ListRow(label: .action(title: Texts["stored_key_copy"], icon: \.copy),
                        kind: .button { copy(recoveryKey) })
            } else {
                ListRow(label: .action(title: Texts["stored_key_show"], icon: \.key),
                        kind: .button { Task { await show() } })
                    .disabled(settings.isBusy)
            }
        } footer: {
            Text(isMain ? Texts["stored_key_show_note"] : Texts["stored_key_own_note"])
                .compoundListSectionFooter()
        }
    }
    
    private var history: some View {
        Section {
            ForEach(Array(settings.uses.prefix(5).enumerated()), id: \.offset) { _, use in
                ListRow(label: .plain(title: Texts["key_use_\(use.action)"],
                                      description: use.at.formatted(date: .abbreviated, time: .shortened)),
                        kind: .label)
            }
        } header: {
            Text(Texts["key_history"])
                .compoundListSectionHeader()
        }
    }
    
    /// Asks for Face ID or the passcode first, because the key opens every encrypted message.
    private func show() async {
        let context = LAContext()
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) {
            guard await (try? context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: Texts["stored_key_show"])) == true else { return }
        }
        await settings.showKey()
    }
    
    private func copy(_ recoveryKey: String) {
        UIPasteboard.general.setItems([["public.utf8-plain-text": recoveryKey]], options: [.expirationDate: Date.now + 600])
    }
}

extension View {
    /// Loads the key settings with the screen and asks the member before opting out.
    func storedKey(_ settings: StoredKeySettings?,
                   isAskingToOptOut: Binding<Bool>,
                   recoveryState: SecureBackupRecoveryState,
                   onCreateOwnKey: @escaping () -> Void) -> some View {
        modifier(StoredKeyModifier(settings: settings, isAskingToOptOut: isAskingToOptOut, recoveryState: recoveryState, onCreateOwnKey: onCreateOwnKey))
    }
}

private struct StoredKeyModifier: ViewModifier {
    let settings: StoredKeySettings?
    @Binding var isAskingToOptOut: Bool
    let recoveryState: SecureBackupRecoveryState
    let onCreateOwnKey: () -> Void
    
    /// The SDK notices only with its next sync that there is no key any more.
    private var canCreateOwnKey: Bool {
        settings?.needsOwnKey == true && recoveryState == .disabled
    }
    
    func body(content: Content) -> some View {
        content
            .task { await settings?.load() }
            .onDisappear { settings?.hideKey() }
            .onChange(of: canCreateOwnKey) { _, canCreateOwnKey in
                guard canCreateOwnKey else { return }
                settings?.needsOwnKey = false
                onCreateOwnKey()
            }
            .alert(Texts["opt_out_title"], isPresented: $isAskingToOptOut) {
                Button(Texts["opt_out_confirm"], role: .destructive) { Task { await settings?.choose(.optOut) } }
                Button(L10n.actionCancel, role: .cancel) { }
            } message: {
                Text(Texts["opt_out_message"])
            }
            .alert(Texts["key_settings_failed"], isPresented: hasFailed) { }
    }
    
    private var hasFailed: Binding<Bool> {
        Binding { settings?.hasFailed ?? false } set: { settings?.hasFailed = $0 }
    }
}

/// Our own texts, from `SENS.xcstrings`.
private enum Texts {
    static subscript(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: nil, table: "SENS")
    }
}
