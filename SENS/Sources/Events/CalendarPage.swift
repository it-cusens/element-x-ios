//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import EventKitUI
import SwiftUI

/// Apple's own page for a new calendar entry, filled in with an event card.
///
/// The member sees it and saves it. It runs outside of our app, which never sees the calendar and needs no permission.
struct CalendarPage: UIViewControllerRepresentable {
    let card: EventCard
    
    @Environment(\.dismiss) private var dismiss
    
    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let entry = EKEvent(eventStore: store)
        entry.title = card.title
        entry.startDate = card.start
        entry.endDate = card.end ?? card.start.addingTimeInterval(60 * 60)
        entry.timeZone = card.timeZone
        entry.location = card.place.isEmpty ? card.link?.absoluteString : card.place
        entry.url = card.link
        entry.notes = card.note.isEmpty ? nil : card.note
        
        let page = EKEventEditViewController()
        page.eventStore = store
        page.event = entry
        page.editViewDelegate = context.coordinator
        return page
    }
    
    func updateUIViewController(_ page: EKEventEditViewController, context: Context) { }
    
    func makeCoordinator() -> Coordinator {
        Coordinator { dismiss() }
    }
    
    final class Coordinator: NSObject, EKEventEditViewDelegate {
        private let close: () -> Void
        
        init(close: @escaping () -> Void) {
            self.close = close
        }
        
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            close()
        }
    }
}
