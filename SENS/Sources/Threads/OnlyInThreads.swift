//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import MatrixRustSDK
import SwiftUI

// Conversations where most members write only in threads, for example "Anunțuri".

extension RoomInfoProxyProtocol {
    /// Whether the member can answer in a thread, but not write a message of its own.
    ///
    /// Our server refuses such a message by the same two levels (`threads_only.py`, role `matrix` in the Infrastructure repository).
    var ownUserWritesOnlyInThreads: Bool {
        guard !isEncrypted, let powerLevels else { return false }
        // No app sends `emote` events, so they always need the room's general level.
        return powerLevels.canOwnUser(sendMessage: .roomMessage) && !powerLevels.canOwnUser(sendMessage: .emote)
    }
    
    /// The thread for a reply that the member typed into the notification of a message.
    func threadRootEventID(forReplyTo eventID: String?, in threadRootEventID: String?) -> String? {
        threadRootEventID ?? (ownUserWritesOnlyInThreads ? eventID : nil)
    }
}

extension EnvironmentValues {
    /// Whether to leave polls and stickers out of what the member can add, because the server would refuse theirs.
    @Entry var writesOnlyInThreads = false
}

extension TimelineViewState {
    /// Whether the member has to go to a thread to write.
    var needsThreadToWrite: Bool {
        writesOnlyInThreads && !timelineKind.isThread
    }
    
    /// What swiping a message does.
    func replyAction(for item: EventBasedTimelineItemProtocol) -> TimelineItemMenuAction {
        needsThreadToWrite ? .replyInThread : .reply(isThread: item.properties.isThreaded)
    }
}

/// Stands where members write in other conversations.
struct OnlyInThreadsHint: View {
    var body: some View {
        Text(String(format: String(localized: "only_in_threads_hint", table: "Threads"), L10n.actionReplyInThread))
            .font(.compound.bodyMD)
            .foregroundStyle(.compound.textSecondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .padding(.bottom, 12)
    }
}

// MARK: - Previews

struct OnlyInThreadsHint_Previews: PreviewProvider {
    static var previews: some View {
        OnlyInThreadsHint()
    }
}
