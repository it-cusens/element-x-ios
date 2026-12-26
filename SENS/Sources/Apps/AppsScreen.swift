//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

extension NavigationTabCoordinator.Tab where Tag == UserSessionFlowCoordinator.HomeTab {
    /// The tab with all of SENS's apps, beside the conversations.
    static func sensApps(_ memberApps: MemberApps) -> Self {
        let navigationStackCoordinator = NavigationStackCoordinator()
        navigationStackCoordinator.setRootCoordinator(AppsScreenCoordinator(memberApps: memberApps))
        return .init(coordinator: navigationStackCoordinator,
                     details: .init(tag: .apps, title: AppsTexts["apps"], icon: \.grid, selectedIcon: \.grid))
    }
}

final class AppsScreenCoordinator: CoordinatorProtocol {
    private let memberApps: MemberApps
    
    init(memberApps: MemberApps) {
        self.memberApps = memberApps
    }
    
    func toPresentable() -> AnyView {
        AnyView(AppsScreen(memberApps: memberApps))
    }
}

struct AppsScreen: View {
    let memberApps: MemberApps
    
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    
    var body: some View {
        ZStack { content } // One view for all states. Otherwise each change of state would load again.
            .navigationTitle(AppsTexts["apps"])
            .navigationBarTitleDisplayMode(Compound.supportsGlass ? .inline : .automatic)
            .toolbar { toolbar }
            .toolbarRole(Compound.supportsGlass ? .editor : .automatic)
            .greenHeader()
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await memberApps.load()
            }
    }
    
    /// As above the conversations. iOS 26 moves a large title along with the list, so it would be behind the green header.
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .title) {
                Text(AppsTexts["apps"])
                    .font(.compound.headingLGBold)
                    .foregroundStyle(.compound.textPrimary, inGreenHeader: .white)
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }
    
    @ViewBuilder
    private var content: some View {
        if !memberApps.apps.isEmpty {
            list
        } else if memberApps.loadState == .loading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.compound.bgCanvasDefault)
        } else if memberApps.loadState == .loaded {
            noApps
        } else {
            notLoaded
        }
    }
    
    private var list: some View {
        Form {
            Section {
                ForEach(memberApps.apps) { app in
                    ListRow(kind: .custom {
                        // Not in a page inside our app: only the browser remembers that the member is signed in to SENS.
                        Button { openURL(app.url) } label: { AppLabel(app: app) }
                            .accessibilityAddTraits(.isLink)
                    })
                }
            } footer: {
                Text(AppsTexts["apps_footer"])
                    .compoundListSectionFooter()
            }
        }
        .compoundList()
        .refreshable { await memberApps.load() }
    }
    
    private var noApps: some View {
        message(title: AppsTexts["apps_none"], subtitle: AppsTexts["apps_none_message"]) { EmptyView() }
    }
    
    private var notLoaded: some View {
        message(title: AppsTexts["apps_not_loaded"], subtitle: AppsTexts["apps_not_loaded_message"]) {
            VStack(spacing: 16) {
                Button(AppsTexts["apps_open_page"]) { openURL(SENSConfiguration.appsPageURL) }
                    .buttonStyle(.compound(.primary))
                Button(L10n.actionTryAgain) { Task { await memberApps.load() } }
                    .buttonStyle(.compound(.secondary))
            }
        }
    }
    
    private func message(title: String, subtitle: String, @ViewBuilder buttons: @escaping () -> some View) -> some View {
        FullscreenDialog {
            TitleAndIcon(title: title, subtitle: subtitle, icon: \.grid, iconStyle: .default)
        } bottomContent: {
            buttons()
        }
        .background()
        .backgroundStyle(.compound.bgCanvasDefault)
    }
}

/// Compound's own label for a row with a picture shows only one line of the description.
private struct AppLabel: View {
    let app: MemberApp
    
    var body: some View {
        HStack(spacing: ListRowPadding.labelIconSpacing) {
            AppIcon(app: app)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                    .font(.compound.bodyLG)
                    .foregroundStyle(.compound.textPrimary)
                if !app.description.isEmpty {
                    Text(app.description)
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(ListRowPadding.insets)
    }
}

/// The app's own picture, or its first letter if it has none that an iPhone can show.
private struct AppIcon: View {
    let app: MemberApp
    
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 40
    
    var body: some View {
        picture
            .frame(width: size, height: size)
            .background(.white, in: shape) // The pictures are made for a light page.
            .clipShape(shape)
            .overlay { shape.stroke(.compound.borderDisabled) }
            .accessibilityHidden(true)
    }
    
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: size / 4)
    }
    
    @ViewBuilder
    private var picture: some View {
        if let image = app.iconData.flatMap(UIImage.init) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .padding(size / 10)
        } else {
            Text(app.name.prefix(1).uppercased())
                .font(.compound.headingSMSemibold)
                .foregroundStyle(.compound.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.compound.bgSubtleSecondary)
        }
    }
}

// MARK: - Texts

/// Our own texts, from `Apps.xcstrings`.
enum AppsTexts {
    static subscript(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: nil, table: "Apps")
    }
}

// MARK: - Previews

struct AppsScreen_Previews: PreviewProvider {
    private static let apps = [
        app("Docs", "Ghidurile și documentele SENS, scrise împreună."),
        app("Email", "Căsuța ta de e-mail SENS."),
        app("Drive", "Fișierele tale și ale filialei, la un loc."),
        app("Plan", ""),
        app("Meet", "Ședințe video, direct din browser."),
        app("Forms", "Formulare: cereri, înscrieri, sondaje."),
        app("Comisii și departamente", "Cere să te alături unei comisii sau unui departament.")
    ]
    
    static var previews: some View {
        screen(.init(mock: apps))
            .previewDisplayName("Apps")
        screen(.init(mock: [], loadState: .loading))
            .previewDisplayName("Loading")
        screen(.init(mock: []))
            .previewDisplayName("No apps")
        screen(.init(mock: [], loadState: .failed))
            .previewDisplayName("Not loaded")
    }
    
    private static func screen(_ memberApps: MemberApps) -> some View {
        ElementNavigationStack { AppsScreen(memberApps: memberApps) }
    }
    
    private static func app(_ name: String, _ description: String) -> MemberApp {
        .init(id: name, name: name, description: description, url: "https://example.com", icon: nil)
    }
}
