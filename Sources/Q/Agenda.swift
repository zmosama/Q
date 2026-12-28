import AppKit
import EventKit
import Observation
import QCore
import SwiftUI

/// The next things in his calendars. Read-only: Q never writes an event.
@MainActor @Observable
final class Agenda {
    struct Event: Identifiable, Equatable {
        var id: String, title: String, start: Date, end: Date, place: String, calendar: String, color: Color
    }
    enum Access { case unknown, granted, denied }
    var access = Access.unknown
    var events: [Event] = []
    @ObservationIgnored private let store = EKEventStore()

    func start() {
        refresh()
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// macOS shows its question once; after a no, only System Settings can change it.
    func ask() {
        guard EKEventStore.authorizationStatus(for: .event) == .notDetermined else {
            if access == .denied, let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(u) }
            return
        }
        guard Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") != nil else { return }
        NSApp.activate(ignoringOtherApps: true)
        store.requestFullAccessToEvents { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.store.reset(); self?.refresh() }
        }
    }

    func refresh() {
        guard !demo else { return }
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .granted
        case .notDetermined: access = .unknown
        default: access = .denied
        }
        guard access == .granted else { if !events.isEmpty { events = [] }; return }
        let now = Date()
        let found = store.events(matching: store.predicateForEvents(withStart: now, end: now + 7 * 86400, calendars: nil))
            .filter { e in !e.isAllDay && e.endDate > now && e.status != .canceled && e.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } != true }
            .sorted { $0.startDate < $1.startDate }.prefix(12)
            .map { Event(id: $0.calendarItemIdentifier, title: $0.title ?? "", start: $0.startDate, end: $0.endDate, place: oneLine($0.location ?? ""),
                         calendar: $0.calendar?.title ?? "", color: $0.calendar.map { Color(cgColor: $0.cgColor) } ?? Tint.calendar) }
        if events != Array(found) { events = Array(found) }
    }
}


@MainActor func when(_ e: Agenda.Event, now: Date = Date()) -> String {
    let m = Int((e.start.timeIntervalSince(now) / 60).rounded(.up))
    if m <= 0 { return tr("Now", "دلوقتي") }
    if m < 60 { return tr("in \(m) min", "بعد \(m) د") }
    return dayTime(e.start)
}
@MainActor func dayTime(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: Prefs.shared.language == .ar ? "ar_EG@numbers=latn" : "en")
    f.timeStyle = .short; f.dateStyle = .none
    let time = f.string(from: d), c = Calendar.current
    if c.isDateInToday(d) { return time }
    if c.isDateInTomorrow(d) { return tr("Tomorrow", "بكرة") + " " + time }
    f.setLocalizedDateFormatFromTemplate("EEE")
    return f.string(from: d) + " " + time
}

struct CalendarCard: View {
    var model: Model
    var body: some View {
        let a = model.agenda
        // "in 25 min" counts down by itself: the list of events does not change for hours
        TimelineView(.periodic(from: .now, by: 30)) { _ in
        Card(tint: Tint.calendar, active: a.events.first.map { $0.start.timeIntervalSinceNow < 600 } ?? false) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    CardTitle(title: tr(Section.calendar.title), icon: Section.calendar.icon, tint: Tint.calendar)
                    Spacer()
                    if let e = a.events.first { Text(when(e)).font(.system(size: 12, weight: .semibold)).monospacedDigit() }
                }
                if a.access != .granted { AccessButton(agenda: a) }
                else if let e = a.events.first {
                    Text(verbatim: e.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if a.events.count > 1 {
                        Text(verbatim: "\(dayTime(a.events[1].start)) · \u{2068}\(a.events[1].title)\u{2069}").font(.system(size: 11)).foregroundStyle(Ink.secondary).lineLimit(1)
                    } else if !e.place.isEmpty { Text(verbatim: e.place).font(.system(size: 11)).foregroundStyle(Ink.secondary).lineLimit(1) }
                } else { Text(tr("Nothing in the next 7 days", "مفيش مواعيد الأسبوع ده")).font(.system(size: 12)).foregroundStyle(Ink.muted) }
            }
        }
        }
    }
}

struct AccessButton: View {
    var agenda: Agenda
    var body: some View {
        Chip(title: agenda.access == .denied ? tr("Allow in System Settings", "اسمح من إعدادات الماك") : tr("Allow calendar access", "اسمح بقراءة المواعيد"),
             icon: "lock.open", tint: Tint.calendar, on: false) { agenda.ask() }
    }
}

struct CalendarDetail: View {
    var agenda: Agenda
    var body: some View {
        if agenda.access != .granted { AccessButton(agenda: agenda) }
        else if agenda.events.isEmpty { Text(tr("Nothing in the next 7 days", "مفيش مواعيد الأسبوع ده")).font(.system(size: 13)).foregroundStyle(Ink.secondary) }
        ForEach(Array(agenda.events.enumerated()), id: \.offset) { _, e in
            HStack(spacing: 9) {
                Capsule().fill(e.color).frame(width: 3, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: e.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(verbatim: [e.calendar, e.place].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(Ink.secondary).lineLimit(1)
                }
                Spacer(minLength: 10)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(when(e)).font(.system(size: 13, weight: .semibold))
                    Text(verbatim: clock(e.end.timeIntervalSince(e.start) / 60) + " " + tr("h", "س")).font(.system(size: 11)).foregroundStyle(Ink.muted)
                }
                .monospacedDigit().fixedSize()
            }
        }
    }
}
