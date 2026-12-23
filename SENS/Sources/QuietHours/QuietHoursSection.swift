//
// Copyright 2026 SENS
//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE in the repository root for full details.
//

import Compound
import SwiftUI

/// The part of the notification settings about the hours without sound.
struct QuietHoursSection: View {
    @State private var quietHours: QuietHours
    
    init(_ quietHours: QuietHours = .saved()) {
        _quietHours = State(initialValue: quietHours)
    }
    
    var body: some View {
        Section {
            ListRow(label: .plain(title: Texts["quiet_hours"]), kind: .toggle(saved.isOn))
            
            if quietHours.isOn {
                timeRow(Texts["quiet_hours_start"], time: saved.start)
                timeRow(Texts["quiet_hours_end"], time: saved.end)
                ListRow(label: .plain(title: Texts["quiet_hours_exceptions"]), kind: .toggle(saved.letsCallsAndMentionsThrough))
            }
        } footer: {
            Text(footer)
                .compoundListSectionFooter()
        }
    }
    
    private func timeRow(_ title: String, time: Binding<Int>) -> some View {
        ListRow(kind: .custom {
            DatePicker(title,
                       selection: Binding { Calendar.current.date(minutesAfterMidnight: time.wrappedValue) }
                           set: { time.wrappedValue = Calendar.current.minutesAfterMidnight(of: $0) },
                       displayedComponents: .hourAndMinute)
                .font(.compound.bodyLG)
                .foregroundStyle(.compound.textPrimary)
                .padding(.horizontal, ListRowPadding.horizontal)
                .padding(.vertical, 6)
        })
    }
    
    /// Saves each change at once. One that can't be saved doesn't show either.
    private var saved: Binding<QuietHours> {
        Binding {
            quietHours
        } set: { changed in
            do {
                try changed.save()
                quietHours = changed
            } catch {
                MXLog.error("[SENS] Can't save the quiet hours: \(error)")
            }
        }
    }
    
    private var footer: String {
        guard quietHours.isOn else { return Texts["quiet_hours_off"] }
        guard quietHours.start != quietHours.end else { return Texts["quiet_hours_same_times"] }
        
        let times = [quietHours.start, quietHours.end].map {
            Calendar.current.date(minutesAfterMidnight: $0).formatted(date: .omitted, time: .shortened)
        }
        return String(format: Texts[quietHours.letsCallsAndMentionsThrough ? "quiet_hours_on" : "quiet_hours_on_without_exceptions"], times[0], times[1])
    }
}

/// Our own texts, from `QuietHours.xcstrings`.
private enum Texts {
    static subscript(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: nil, table: "QuietHours")
    }
}

// MARK: - Previews

struct QuietHoursSection_Previews: PreviewProvider {
    static var previews: some View {
        Form {
            QuietHoursSection(QuietHours())
            QuietHoursSection(QuietHours(isOn: true))
            QuietHoursSection(QuietHours(isOn: true, letsCallsAndMentionsThrough: false))
            QuietHoursSection(QuietHours(isOn: true, start: 0, end: 0))
        }
        .compoundList()
    }
}
