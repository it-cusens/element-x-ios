//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// An office in a small frame, which nobody can type into their name or their status.
private struct RoleBadge: View {
    let role: String
    
    var body: some View {
        Text(role)
            .font(.compound.bodySM)
            .foregroundStyle(.compound.textPrimary) // The paler grey has a contrast of 4.2 on this background, 4.5 is needed.
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.compound.bgSubtlePrimary, in: .rect(cornerRadius: 10))
    }
}

/// All offices of a person under each other, or nothing.
struct RoleBadges: View {
    let userID: String
    var alignment: HorizontalAlignment = .leading
    
    var body: some View {
        let roles = Roles.shared.of(userID)
        if !roles.isEmpty {
            VStack(alignment: alignment, spacing: 4) {
                ForEach(Array(roles.enumerated()), id: \.offset) { RoleBadge(role: $0.element) }
            }
        }
    }
}

extension View {
    /// Adds a sender's highest office to their name over a message.
    func withRole(of userID: String) -> some View {
        NameWithRole(name: self, userID: userID)
    }
}

/// The office goes under the name when there isn't enough room for both. It's never cut off, because "Vicepreședinte · Cluj"
/// without its end would be a vice president of the whole party.
private struct NameWithRole<Name: View>: View {
    let name: Name
    let userID: String
    
    var body: some View {
        if let role = Roles.shared.of(userID).first {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    name
                    RoleBadge(role: role)
                }
                VStack(alignment: .leading, spacing: 2) {
                    name
                    RoleBadge(role: role)
                }
            }
            .padding(.bottom, 11) // The message covers 8 of it. The frame has the same colour, so it mustn't touch the message.
        } else {
            name
        }
    }
}

/// A sender's highest office for VoiceOver, only where the screen shows it too: not in private chats, and not again for the
/// next message of the same person.
struct SpokenRole: View {
    @Environment(\.timelineContext) private var context
    @Environment(\.timelineGroupStyle) private var groupStyle
    
    let timelineItem: EventBasedTimelineItemProtocol
    
    var body: some View {
        if !timelineItem.isOutgoing, groupStyle.shouldShowSenderDetails, context?.viewState.isDM != true,
           let role = Roles.shared.of(timelineItem.sender.id).first {
            Text(role)
        }
    }
}

// MARK: - Previews

struct RoleBadge_Previews: PreviewProvider {
    private static let people = [("@ana.pop:cusens.eu", "Ana Pop", ["Președinte"]),
                                 ("@maria.pop:cusens.eu", "Maria Pop", ["Vicepreședinte", "Coordonare · IT"]),
                                 ("@ion.pop:cusens.eu", "Alexandru-Ioan Popescu-Constantinescu", ["Co-președinte · București Sector 1", "Consiliul Național"]),
                                 ("@dan.pop:cusens.eu", "Dan Pop", [])]
    private static let timeline = TimelineViewModel.mock
    private static let members = RoomMembersListScreenViewModel(userSession: UserSessionMock(.init()),
                                                                roomProxy: JoinedRoomProxyMock(.init(name: "General", members: [])),
                                                                userIndicatorController: UserIndicatorControllerMock(),
                                                                analytics: AnalyticsServiceMock(.init()))
    
    static var previews: some View {
        withRoles { messages }
            .previewDisplayName("Messages")
        withRoles { messages }
            .dynamicTypeSize(.accessibility3)
            .previewDisplayName("Messages, large text")
        withRoles { memberList }
            .previewDisplayName("Member list")
        withRoles { profile }
            .previewDisplayName("Profile")
    }
    
    private static func withRoles(@ViewBuilder _ content: () -> some View) -> some View {
        Roles.shared.byPerson = Dictionary(uniqueKeysWithValues: people.map { ($0.0, $0.2) })
        return content()
    }
    
    private static var messages: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(people, id: \.0) { id, name, _ in
                RoomTimelineItemView(viewState: .init(item: TextRoomTimelineItem(id: .randomEvent,
                                                                                 timestamp: .mock,
                                                                                 isOutgoing: false,
                                                                                 isEditable: false,
                                                                                 canBeRepliedTo: true,
                                                                                 sender: .init(id: id, displayName: name),
                                                                                 content: .init(body: "Ne vedem joi la 18:00.")),
                                                      groupStyle: .single))
            }
        }
        .environmentObject(timeline.context)
        .environment(\.timelineContext, timeline.context)
    }
    
    private static var memberList: some View {
        VStack(spacing: 0) {
            ForEach(people, id: \.0) { id, name, _ in
                RoomMembersListScreenMemberCell(listEntry: .init(member: member(id, name), verificationState: .notVerified), isLast: false, context: members.context)
            }
        }
    }
    
    private static var profile: some View {
        Form {
            AvatarHeaderView(member: member(people[1].0, people[1].1), avatarSize: .user(on: .memberDetails), mediaProvider: MediaProviderMock(.init())) { }
        }
        .compoundList()
    }
    
    private static func member(_ id: String, _ name: String) -> RoomMemberDetails {
        RoomMemberDetails(withProxy: RoomMemberProxyMock(with: .init(userID: id, displayName: name, membership: .join)))
    }
}
