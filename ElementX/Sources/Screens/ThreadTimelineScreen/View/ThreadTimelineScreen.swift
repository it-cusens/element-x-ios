//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct ThreadTimelineScreen: View {
    @ObservedObject private var context: ThreadTimelineScreenViewModelType.Context
    @ObservedObject private var timelineContext: TimelineViewModelType.Context
    private let composerToolbar: ComposerToolbar
    private let threadNotifications: ThreadNotifications? // SENS:
    
    init(context: ThreadTimelineScreenViewModelType.Context,
         timelineContext: TimelineViewModelType.Context,
         composerToolbar: ComposerToolbar,
         threadNotifications: ThreadNotifications?) {
        self.context = context
        self.timelineContext = timelineContext
        self.composerToolbar = composerToolbar
        self.threadNotifications = threadNotifications
    }
    
    var body: some View {
        TimelineView(timelineContext: timelineContext)
            .background(.compound.bgCanvasDefault)
            .toolbarRole(RoomHeaderView.toolbarRole)
            .fixesTitleViewOnCancelledPop()
            .navigationTitle(L10n.commonThread)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .toolbarBackground(.visible, for: .navigationBar) // Fix the toolbar's background.
            .greenHeader() // SENS
            .navigationBarBackButtonHidden(isMessageSelectionActive)
            .timelineMediaPreview(viewModel: $context.mediaPreviewViewModel)
            .overlay(alignment: .top) {
                FloatingDateBadge(dateText: timelineContext.floatingDate?.formattedDateSeparator()) {
                    timelineContext.send(viewAction: .scrollToFirstItemForCurrentDate)
                }
                .padding(.top, 13)
            }
            .overlay(alignment: .bottomTrailing) {
                VStack(spacing: 16) {
                    // SENS: up to the message that started the thread.
                    TimelineScrollButton(direction: .up,
                                         isHidden: !timelineContext.viewState.shouldShowJumpToThreadStart,
                                         label: String(localized: "jump_to_thread_start", table: "SENS")) {
                        timelineContext.send(viewAction: .scrollToThreadStart)
                    }
                    
                    TimelineScrollButton(isHidden: !timelineContext.viewState.shouldShowScrollToBottomButton) {
                        timelineContext.send(viewAction: .scrollToBottom)
                    }
                }
                .padding() // SENS: like in a conversation.
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    composer
                        .padding(.top, 8)
                        .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
                        .environmentObject(timelineContext)
                        .environment(\.timelineContext, timelineContext)
                        // Make sure the reply header honours the hideTimelineMedia setting too.
                        .environment(\.shouldAutomaticallyLoadImages, !timelineContext.viewState.hideTimelineMedia)
                        .collapsedInPlace(isMessageSelectionActive)
                    
                    if isMessageSelectionActive {
                        TimelineMessageSelectionActionBar(context: timelineContext)
                    }
                }
            }
            .particleEffect(timelineContext.viewState.particleEffect)
    }
    
    private var isMessageSelectionActive: Bool {
        timelineContext.viewState.messageSelection.isActive
    }
    
    @ViewBuilder
    private var composer: some View {
        if context.viewState.canSendMessage {
            composerToolbar
                .environment(\.writesOnlyInThreads, timelineContext.viewState.writesOnlyInThreads) // SENS
        } else {
            ComposerDisabledView()
        }
    }
    
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // .principal + .primaryAction works better than .navigation leading + trailing
        // as the latter disables interaction in the action button for rooms with long names
        ToolbarItem(placement: .principal) {
            RoomHeaderView(roomName: L10n.commonThread,
                           roomSubtitle: context.viewState.roomTitle,
                           roomAvatar: context.viewState.roomAvatar,
                           dmRecipientDetails: context.viewState.dmRecipientDetails,
                           roomHistorySharingState: context.viewState.roomHistorySharingState,
                           mediaProvider: context.mediaProvider) {
                // There is no action but the iOS 26 designs have it looking like a button.
            }
        }
        
        if isMessageSelectionActive {
            TimelineMessageSelectionToolbar {
                timelineContext.send(viewAction: .clearMessageSelection)
            }
        } else if let threadNotifications, let isOn = threadNotifications.isOn { // SENS: The bell.
            ToolbarItem(placement: .primaryAction) {
                ThreadNotificationsButton(isOn: isOn, isBusy: threadNotifications.isBusy, action: threadNotifications.toggle)
                    .greenHeaderButton()
            }
            .withoutGlassInGreenHeader()
        }
    }
}
