//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// Finds a GIF. A tap on one sends it.
struct GIFSearchScreen: View {
    private let send: (GIFLink) -> Void
    
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var search: GIFSearch
    @State private var isSearching = false
    @State private var columnCount = 2
    
    private let feedbackGenerator = UIImpactFeedbackGenerator(style: .heavy)
    
    init(search: GIFSearch, send: @escaping (GIFLink) -> Void) {
        _search = State(initialValue: search)
        self.send = send
    }
    
    var body: some View {
        ElementNavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.compound.bgCanvasDefault)
                .safeAreaInset(edge: .bottom, spacing: 0) { source }
                .navigationTitle("GIF")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.actionCancel) { dismiss() }
                    }
                }
                .isSearching($isSearching)
                .searchable(text: $search.text, placement: .navigationBarDrawer(displayMode: .always), prompt: GIFTexts["search"])
                .onSubmit(of: .search) { search.search() }
                .compoundSearchField()
        }
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(isSearching ? .hidden : .visible)
        .task(id: search.request) { await search.load() }
    }
    
    @ViewBuilder
    private var content: some View {
        switch search.results {
        case .loading:
            ProgressView()
        case .found(let pictures) where pictures.isEmpty:
            message(GIFTexts["nothing_found"])
        case .found(let pictures):
            grid(of: pictures)
        case .failed(let failure):
            message(GIFTexts[failure == .tooManySearches ? "too_many_searches" : "no_answer"], canTryAgain: true)
        }
    }
    
    private func grid(of pictures: [Giphy.Picture]) -> some View {
        ScrollView {
            HStack(alignment: .top, spacing: 8) {
                ForEach(Array(pictures.columns(columnCount).enumerated()), id: \.offset) { _, column in
                    LazyVStack(spacing: 8) {
                        ForEach(column) { button(for: $0) }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .id(search.request) // Starts at the top again.
        .onGeometryChange(for: Int.self) { max(2, Int($0.size.width / 190)) } action: { columnCount = $0 }
    }
    
    private func button(for picture: Giphy.Picture) -> some View {
        Button {
            feedbackGenerator.impactOccurred()
            send(picture.gif)
            dismiss()
        } label: {
            GIFPicture(gif: picture.preview, isPlaying: !reducesMotion)
                .aspectRatio(picture.aspectRatio, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(picture.description)
        .accessibilityHint(L10n.actionSend)
    }
    
    private func message(_ text: String, canTryAgain: Bool = false) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(text)
                    .font(.compound.bodyLG)
                    .foregroundStyle(.compound.textSecondary)
                    .multilineTextAlignment(.center)
                
                if canTryAgain {
                    Button(L10n.actionTryAgain) { search.tryAgain() }
                        .buttonStyle(.compound(.secondary, size: .medium))
                        .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment) // A long one starts at its top.
        .scrollBounceBehavior(.basedOnSize)
    }
    
    /// GIPHY's rules want its name wherever its pictures are searched, in these words.
    private var source: some View {
        VStack(spacing: 2) {
            Text(verbatim: "Powered By GIPHY")
                .font(.compound.bodySMSemibold)
                .foregroundStyle(.compound.textPrimary)
            Text(GIFTexts["giphy_sees"])
                .font(.compound.bodyXS)
                .foregroundStyle(.compound.textSecondary)
        }
        .multilineTextAlignment(.center)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1) // Leaves room for the GIFs.
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.compound.bgCanvasDefault)
    }
}

private extension Giphy.Picture {
    var aspectRatio: CGFloat {
        preview.size.map { $0.width / $0.height } ?? 1
    }
}

private extension [Giphy.Picture] {
    /// Puts each picture below the shortest column, so that GIPHY's best ones stay at the top.
    func columns(_ count: Int) -> [[Giphy.Picture]] {
        var columns = [[Giphy.Picture]](repeating: [], count: count)
        var heights = [CGFloat](repeating: 0, count: count)
        for picture in self {
            let shortest = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            columns[shortest].append(picture)
            heights[shortest] += 1 / picture.aspectRatio
        }
        return columns
    }
}

// MARK: - In the box for messages

extension View {
    /// Opens the search from the button in the message box, see ``offersGIFs()``.
    func findsGIFs(for context: ComposerToolbarViewModel.Context) -> some View {
        modifier(FindsGIFsModifier(context: context))
    }
    
    /// Puts a small "GIF" into the empty message box, like other chat apps do.
    func offersGIFs() -> some View {
        modifier(OffersGIFsModifier())
    }
}

private struct FindsGIFsModifier: ViewModifier {
    @ObservedObject var context: ComposerToolbarViewModel.Context
    
    @Environment(\.giphy) private var giphy
    @State private var search: GIFSearch?
    
    func body(content: Content) -> some View {
        content
            .environment(\.findGIF, action)
            .sheet(item: $search) { search in
                GIFSearchScreen(search: search) { context.send(viewAction: .sendGIF($0)) }
            }
    }
    
    private var action: (() -> Void)? {
        guard let giphy, context.viewState.isEmptyBox else { return nil }
        return {
            context.composerFocused = false
            search = GIFSearch(giphy: giphy)
        }
    }
}

private struct OffersGIFsModifier: ViewModifier {
    @Environment(\.findGIF) private var findGIF
    
    func body(content: Content) -> some View {
        HStack(spacing: 8) {
            content
            
            if let findGIF {
                button(action: findGIF)
            }
        }
    }
    
    private func button(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: "GIF")
                .font(.compound.bodyXSSemibold)
                .foregroundStyle(.compound.iconSecondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .overlay {
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(.compound.iconSecondary, lineWidth: 1.5)
                }
                .frame(minHeight: ComposerConstant.minHeight)
                // Easy to hit, without making the box larger.
                .padding(Self.space)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(-Self.space)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel(GIFTexts["send"])
    }
    
    private static let space: CGFloat = 12
}

extension GIFSearch: Identifiable { }

extension EnvironmentValues {
    @Entry var giphy: Giphy? = .main
    /// `nil` where the message box has no button for GIFs.
    @Entry fileprivate var findGIF: (() -> Void)?
}

private extension ComposerToolbarViewState {
    /// Whether there's room for the button. Next to a text that isn't sent yet, a GIF would leave open what happens to the text.
    var isEmptyBox: Bool {
        !showSendButton && !isVoiceMessageModeActivated && !composerMode.isEdit && !showsFormattingBar
    }
}

// MARK: - Previews

struct GIFSearchScreen_Previews: PreviewProvider {
    static var previews: some View {
        if let giphy = Giphy.main {
            GIFSearchScreen(search: GIFSearch(giphy: giphy)) { _ in }
        }
    }
}
