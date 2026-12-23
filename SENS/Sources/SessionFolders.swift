//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Foundation

nonisolated extension SessionDirectories {
    /// The account's folders where they are now. Without an app group, as in builds for a free Apple ID, they
    /// lie in the app's own folder, and iOS can give that a new path with an update. The saved path then leads
    /// nowhere, and Element would sign the member out.
    var relocatedIfMoved: SessionDirectories {
        guard !FileManager.default.directoryExists(at: dataDirectory) else { return self }
        
        let current = SessionDirectories(dataDirectory: .sessionsBaseDirectory.appending(component: dataDirectory.lastPathComponent))
        return FileManager.default.directoryExists(at: current.dataDirectory) ? current : self
    }
}
