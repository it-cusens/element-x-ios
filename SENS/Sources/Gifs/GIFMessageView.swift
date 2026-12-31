//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// A message with a GIF.
struct GIFRoomTimelineView: View {
    let timelineItem: TextRoomTimelineItem
    
    // Out here, because Element draws what's in the bubble a second time for VoiceOver, which then would only change that copy.
    @State private var state = GIFMessageState()
    
    var body: some View {
        TimelineStyler(timelineItem: timelineItem) {
            if let gif = timelineItem.content.gif {
                GIFMessageView(gif: gif, state: $state)
                    .id(gif)
            }
        }
        .onChange(of: timelineItem.content.gif) { state = .init() }
    }
}

private struct GIFMessageState {
    /// Set by a tap.
    var plays: Bool?
    var hasFailed = false
}

/// The GIF in it. It plays by itself, unless the member wants less motion, and a tap stops it or lets it go on.
///
/// Whoever hides pictures in the settings sees it after a tap, and GIPHY hears nothing from this phone before that.
private struct GIFMessageView: View {
    let gif: GIFLink
    @Binding var state: GIFMessageState
    
    @Environment(\.shouldAutomaticallyLoadImages) private var loadsByItself
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// For links without a size.
    @State private var loadedSize: CGSize?
    
    private var isShown: Bool {
        loadsByItself || state.plays != nil
    }
    
    private var isPlaying: Bool {
        state.plays ?? !reducesMotion
    }
    
    var body: some View {
        content
            .timelineMediaFrame(size: gif.size ?? loadedSize ?? GIFLoader.sizes[gif.url])
            .contentShape(.rect)
            .onTapGesture(perform: tap)
            .accessibilityRepresentation {
                // Not a button: the bubble reads its parts as one, and there a button is only an action and its label isn't read.
                Text(state.hasFailed ? GIFTexts["not_loaded"] : "GIF")
                    .accessibilityAction(named: actionName, tap)
                    .id(actionName) // Or the bubble keeps the last action, which does nothing any more.
            }
    }
    
    @ViewBuilder
    private var content: some View {
        if state.hasFailed {
            Color.compound.bgSubtleSecondary
                .overlay {
                    Text(GIFTexts["not_loaded"])
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(8)
                }
        } else if isShown {
            GIFPicture(gif: gif, isPlaying: isPlaying) { size in
                loadedSize = size
                GIFLoader.sizes[gif.url] = size
            } onFailure: {
                state.hasFailed = true
            }
            .overlay {
                if !isPlaying {
                    GIFBadge()
                }
            }
        } else {
            Color.compound.bgSubtleSecondary
                .overlay { GIFBadge() }
        }
    }
    
    private var actionName: String {
        if state.hasFailed {
            L10n.actionTryAgain
        } else {
            GIFTexts[isShown && isPlaying ? "stop" : "play"]
        }
    }
    
    private func tap() {
        if state.hasFailed {
            state.hasFailed = false
        } else {
            state.plays = !(isShown && isPlaying)
        }
    }
}

/// Lies on a GIF that stands still.
private struct GIFBadge: View {
    var body: some View {
        Text(verbatim: "GIF")
            .font(.compound.bodySMSemibold)
            .foregroundStyle(.white)
            .padding(12)
            .background(.black.opacity(0.6), in: .circle)
    }
}

nonisolated enum GIFTexts {
    static subscript(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: nil, table: "Gifs")
    }
}

// MARK: - Previews

struct GIFMessageView_Previews: PreviewProvider {
    static let viewModel = TimelineViewModel.mock
    
    static var previews: some View {
        VStack(spacing: 20) {
            RoomTimelineItemView(viewState: item(isOutgoing: false))
            RoomTimelineItemView(viewState: item(isOutgoing: true))
            RoomTimelineItemView(viewState: item(isOutgoing: true, isReply: true))
        }
        .environmentObject(viewModel.context)
        .environment(\.timelineContext, viewModel.context)
        .environment(\.shouldAutomaticallyLoadImages, false)
        .previewLayout(.sizeThatFits)
    }
    
    private static func item(isOutgoing: Bool, isReply: Bool = false) -> RoomTimelineItemViewState {
        let reply = TimelineItemReplyDetails.loaded(sender: .init(id: "@ana:example.com", displayName: "Ana"), eventID: "$1",
                                                    eventContent: .message(.text(.init(body: "Am trimis lista."))))
        let item = TextRoomTimelineItem(id: .randomEvent,
                                        timestamp: .mock,
                                        isOutgoing: isOutgoing,
                                        isEditable: false,
                                        canBeRepliedTo: true,
                                        sender: .init(id: "@ana:example.com", displayName: "Ana"),
                                        content: .init(body: "https://media1.giphy.com/media/abc/giphy-downsized.gif#480x270"),
                                        properties: .init(replyDetails: isReply ? reply : nil))
        return RoomTimelineItemViewState(item: item, groupStyle: .single)
    }
}
