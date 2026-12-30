//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct LoadableAvatarImage: View {
    enum Shape {
        case circle
        case roundedRect
        case slanted // SENS
    }
    
    private let url: URL?
    private let name: String?
    private let contentID: String
    private let shape: Shape
    private let avatarSize: Avatars.Size
    private let mediaProvider: MediaProviderProtocol?
    private let onTap: ((URL) -> Void)?
    
    @ScaledMetric private var frameSize: CGFloat
    
    init(url: URL?,
         name: String?,
         contentID: String,
         shape: LoadableAvatarImage.Shape = .circle,
         avatarSize: Avatars.Size,
         mediaProvider: MediaProviderProtocol?,
         onTap: ((URL) -> Void)? = nil) {
        self.url = url
        self.name = name
        self.contentID = contentID
        self.shape = shape
        self.avatarSize = avatarSize
        self.mediaProvider = mediaProvider
        self.onTap = onTap
        
        _frameSize = ScaledMetric(wrappedValue: avatarSize.value)
    }
    
    var body: some View {
        if let onTap, let url {
            Button {
                onTap(url)
            } label: {
                clippedAvatar
            }
            .buttonStyle(.borderless) // Add a button style to stop the whole row being tappable.
        } else {
            clippedAvatar
        }
    }
    
    private var clippedAvatar: some View {
        avatar
            .frame(width: frameSize, height: frameSize)
            .background {
                (shape == .slanted ? Color.compound.bgSubtlePrimary : .compound.bgCanvasDefault) // SENS: shows the slant behind a transparent picture.
                    .allowedDynamicRange(.standard) // Workaround an iOS 27.0 bug where full white goes HDR in a toolbar.
            }
            .avatarShape(shape, scaledSize: _frameSize)
            .allowedDynamicRange(.standard) // Prevent loaded avatars from triggering HDR display.
            .environment(\.shouldAutomaticallyLoadImages, true) // We always load avatars.
    }
    
    @ViewBuilder
    private var avatar: some View {
        if let url {
            LoadableImage(url: url,
                          mediaType: .avatar,
                          size: avatarSize.scaledSize,
                          mediaProvider: mediaProvider) { image in
                image
                    .scaledToFill()
            } placeholder: {
                placeholder // SENS
            }
        } else {
            placeholder // SENS
        }
    }
    
    /// SENS: the letter of a space has the colours of its name in the room list, and a branch has the letter of its place.
    private var placeholder: PlaceholderAvatarImage {
        guard shape == .roundedRect else { return PlaceholderAvatarImage(name: name, contentID: contentID) }
        let shades = Shade.ofSpace(name ?? contentID)
        return PlaceholderAvatarImage(name: name?.withoutBranchWord,
                                      contentID: contentID,
                                      color: DecorativeColor(background: shades.background.color, text: shades.text.color))
    }
}

extension View {
    func avatarShape(_ shape: LoadableAvatarImage.Shape, size: CGFloat) -> some View {
        modifier(AvatarShapeModifier(shape: shape, size: size))
    }
    
    func avatarShape(_ shape: LoadableAvatarImage.Shape, scaledSize: ScaledMetric<CGFloat>) -> some View {
        modifier(AvatarShapeModifier(shape: shape, scaledSize: scaledSize))
    }
}

private struct AvatarShapeModifier: ViewModifier {
    private let shape: LoadableAvatarImage.Shape
    @ScaledMetric private var scaledSize: CGFloat
    
    init(shape: LoadableAvatarImage.Shape, size: CGFloat) {
        self.shape = shape
        _scaledSize = ScaledMetric(wrappedValue: size)
    }
    
    init(shape: LoadableAvatarImage.Shape, scaledSize: ScaledMetric<CGFloat>) {
        self.shape = shape
        _scaledSize = scaledSize
    }
    
    func body(content: Content) -> some View {
        switch shape {
        case .circle:
            content.clipShape(Circle())
        case .roundedRect:
            let shape = RoundedRectangle(cornerRadius: scaledSize / 4)
            content
                .clipShape(shape)
                .overlay(shape.stroke(.compound.iconQuaternaryAlpha, lineWidth: 1))
        case .slanted: // SENS
            content.clipShape(SlantedShape())
        }
    }
}
