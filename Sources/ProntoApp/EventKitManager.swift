import AppKit
import Darwin
import EventKit
import Foundation
import ProntoCore

enum SnoozeOption: String, CaseIterable, Identifiable {
    case oneHour = "In 1 hour"
    case thisEvening = "This evening"
    case tomorrow = "Tomorrow"
    case nextWeek = "Next week"

    var id: String { rawValue }

    func targetDate(from now: Date = Date(), calendar: Calendar = .current) -> Date {
        switch self {
        case .oneHour:
            return now.addingTimeInterval(3600)
        case .thisEvening:
            var comps = calendar.dateComponents([.year, .month, .day], from: now)
            comps.hour = 19
            comps.minute = 0
            let todayEvening = calendar.date(from: comps) ?? now.addingTimeInterval(3600 * 3)
            return todayEvening > now ? todayEvening : now.addingTimeInterval(3600 * 2)
        case .tomorrow:
            let tmr = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86400)
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tmr) ?? tmr
        case .nextWeek:
            let nextW = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86400 * 7)
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: nextW) ?? nextW
        }
    }
}

struct UndoEntry {
    let message: String
    let undo: () async -> Void
}

@MainActor
final class EventKitManager {
    private(set) var eventsAuthorization: EKAuthorizationStatus
    private(set) var remindersAuthorization: EKAuthorizationStatus
    private(set) var calendars: [CalendarSourceInfo] = []
    private(set) var reminderLists: [CalendarSourceInfo] = []
    private(set) var allItems: [CalendarItem] = [] {
        didSet { NotificationCenter.default.post(name: .prontoItemsChanged, object: nil) }
    }
    private(set) var isSampleMode: Bool = false
    var undoBannerMessage: String?
    var isPopoverExpanded: Bool = false

    private let store = EKEventStore()
    private let contactsService: ContactsService
    private let settings: AppSettings
    private var undoStack: [UndoEntry] = []
    private var storeObserver: NSObjectProtocol?
    private var visibleAnchorMonth: Date = Date()
    private var refreshGeneration = 0
    private var sampleItems: [CalendarItem] = []

    init(contactsService: ContactsService, settings: AppSettings) {
        self.contactsService = contactsService
        self.settings = settings
        self.eventsAuthorization = EKEventStore.authorizationStatus(for: .event)
        self.remindersAuthorization = EKEventStore.authorizationStatus(for: .reminder)

        storeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refresh(anchorMonth: self?.visibleAnchorMonth ?? Date())
            }
        }
    }

    deinit {
        if let storeObserver {
            NotificationCenter.default.removeObserver(storeObserver)
        }
    }

    var hasCalendarAccess: Bool {
        eventsAuthorization == .fullAccess
    }

    var hasReminderAccess: Bool {
        remindersAuthorization == .fullAccess
    }

    var canUndo: Bool { !undoStack.isEmpty }

    func bootstrap() async {
        if !hasCalendarAccess && eventsAuthorization == .notDetermined {
            _ = await requestEventsAccess()
        }
        if !hasReminderAccess && remindersAuthorization == .notDetermined {
            _ = await requestRemindersAccess()
        }
        if !hasCalendarAccess && !hasReminderAccess {
            loadSampleDataIfNeeded()
        }
        await refresh(anchorMonth: visibleAnchorMonth)
    }

    func requestEventsAccess() async -> Bool {
        do {
            let granted = try await store.requestFullAccessToEvents()
            eventsAuthorization = EKEventStore.authorizationStatus(for: .event)
            if granted {
                isSampleMode = false
                await refresh(anchorMonth: visibleAnchorMonth)
            }
            return granted
        } catch {
            eventsAuthorization = EKEventStore.authorizationStatus(for: .event)
            return false
        }
    }

    func requestRemindersAccess() async -> Bool {
        do {
            let granted = try await store.requestFullAccessToReminders()
            remindersAuthorization = EKEventStore.authorizationStatus(for: .reminder)
            if granted {
                isSampleMode = false
                await refresh(anchorMonth: visibleAnchorMonth)
            }
            return granted
        } catch {
            remindersAuthorization = EKEventStore.authorizationStatus(for: .reminder)
            return false
        }
    }

    func refresh(anchorMonth: Date) async {
        refreshGeneration += 1
        let generation = refreshGeneration
        visibleAnchorMonth = anchorMonth
        var cal = Calendar.current
        cal.timeZone = settings.activeTimeZone

        let rangeStart: Date
        let rangeEnd: Date
        if isPopoverExpanded {
            let startOfAnchor = cal.date(from: cal.dateComponents([.year, .month], from: anchorMonth)) ?? anchorMonth
            rangeStart = cal.date(byAdding: .day, value: -7, to: startOfAnchor) ?? anchorMonth
            rangeEnd = cal.date(byAdding: .day, value: 38, to: startOfAnchor) ?? anchorMonth.addingTimeInterval(86400 * 38)
        } else {
            let todayStart = cal.startOfDay(for: Date())
            rangeStart = cal.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart
            rangeEnd = cal.date(byAdding: .day, value: 3, to: todayStart) ?? todayStart.addingTimeInterval(86400 * 3)
        }

        if !hasCalendarAccess && !hasReminderAccess {
            isSampleMode = true
            loadSampleDataIfNeeded()
            var merged = sampleItems
            if isPopoverExpanded && settings.showSpecialDays {
                merged.append(contentsOf: SpecialDaysProvider.specialDays(from: rangeStart, to: rangeEnd, calendar: cal, timeZone: settings.activeTimeZone))
            }
            allItems = sortItems(merged)
            return
        }

        isSampleMode = false
        if !sampleItems.isEmpty {
            sampleItems.removeAll(keepingCapacity: false)
        }
        var collected: [CalendarItem] = []

        if hasCalendarAccess {
            autoreleasepool {
                let ekCalendars = store.calendars(for: .event)
                calendars = ekCalendars.map { ekCal in
                    CalendarSourceInfo(
                        id: ekCal.calendarIdentifier,
                        title: ekCal.title,
                        accountTitle: ekCal.source?.title ?? "On My Mac",
                        colorHex: ekCal.color?.hexString ?? "#0A84FF",
                        kind: .event,
                        allowsContentModifications: ekCal.allowsContentModifications
                    )
                }
                let predicate = store.predicateForEvents(withStart: rangeStart, end: rangeEnd, calendars: ekCalendars)
                for ev in store.events(matching: predicate) {
                    collected.append(convert(ev))
                }
            }
        }

        if isPopoverExpanded && hasReminderAccess {
            let ekLists = store.calendars(for: .reminder)
            reminderLists = ekLists.map { list in
                CalendarSourceInfo(
                    id: list.calendarIdentifier,
                    title: list.title,
                    accountTitle: list.source?.title ?? "Reminders",
                    colorHex: list.color?.hexString ?? "#FF9F0A",
                    kind: .reminder,
                    allowsContentModifications: list.allowsContentModifications
                )
            }
            let fetchedReminders = await fetchReminders(in: ekLists, from: rangeStart, to: rangeEnd)
            guard generation == refreshGeneration else { return }
            autoreleasepool {
                for rem in fetchedReminders {
                    collected.append(convert(rem))
                }
            }
        }

        let hasBuiltInBirthdayCal = store.calendars(for: .event).contains { $0.type == .birthday }
        if isPopoverExpanded && settings.showBirthdays && !hasBuiltInBirthdayCal {
            let contactBirthdays = contactsService.birthdays(in: rangeStart, to: rangeEnd, calendar: cal)
            for bday in contactBirthdays {
                let alreadyExists = collected.contains {
                    $0.title.localizedCaseInsensitiveContains(bday.title.replacingOccurrences(of: "'s Birthday", with: ""))
                        && cal.isDate($0.startDate, inSameDayAs: bday.startDate)
                }
                if !alreadyExists {
                    collected.append(bday)
                }
            }
        }

        if isPopoverExpanded && settings.showSpecialDays {
            let specials = SpecialDaysProvider.specialDays(from: rangeStart, to: rangeEnd, calendar: cal, timeZone: settings.activeTimeZone)
            for sp in specials {
                let duplicateHoliday = collected.contains {
                    cal.isDate($0.startDate, inSameDayAs: sp.startDate)
                        && $0.title.localizedCaseInsensitiveContains(sp.title)
                }
                if !duplicateHoliday {
                    collected.append(sp)
                }
            }
        }

        allItems = sortItems(collected)
    }

    func trimToMenuBarWindow() {
        refreshGeneration += 1
        isPopoverExpanded = false
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let minDate = cal.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart
        let maxDate = cal.date(byAdding: .day, value: 3, to: todayStart) ?? todayStart.addingTimeInterval(86400 * 3)
        allItems = allItems.filter { item in
            guard item.kind == .event && !item.isSpecialDay && !item.isBirthday else { return false }
            return item.endDate >= minDate && item.startDate <= maxDate
        }
        malloc_zone_pressure_relief(nil, 0)
    }

    // MARK: - Filtered Queries

    func filteredItems(respectingGroup: Bool = true) -> [CalendarItem] {
        guard respectingGroup else { return allItems }
        return allItems.filter { item in
            if item.isSpecialDay { return settings.showSpecialDays }
            if item.isBirthday { return settings.showBirthdays }
            if let group = settings.activeGroup {
                if item.kind == .event {
                    return group.calendarIds.isEmpty || group.calendarIds.contains(item.calendarId)
                } else {
                    return group.reminderListIds.isEmpty || group.reminderListIds.contains(item.calendarId)
                }
            }
            return !settings.hiddenCalendarIds.contains(item.calendarId)
        }
    }

    func items(on day: Date, calendar: Calendar? = nil) -> [CalendarItem] {
        var cal = calendar ?? Calendar.current
        cal.timeZone = settings.activeTimeZone
        let dayStart = cal.startOfDay(for: day)
        let nextDay = cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
        let isToday = cal.isDateInToday(dayStart)

        let items = filteredItems().filter { item in
            if item.kind == .reminder {
                if item.isCompleted {
                    return cal.isDate(item.startDate, inSameDayAs: dayStart)
                }
                if isToday && item.isOverdue(relativeTo: Date(), calendar: cal) {
                    return true // Pin overdue reminders onto today!
                }
                return cal.isDate(item.startDate, inSameDayAs: dayStart)
            } else {
                if item.isAllDay {
                    return item.startDate < nextDay && item.endDate > dayStart
                }
                return item.startDate < nextDay && item.endDate > dayStart
            }
        }
        return sortAgendaItems(items, forDay: dayStart, calendar: cal)
    }

    func overdueReminders(calendar: Calendar? = nil) -> [CalendarItem] {
        var cal = calendar ?? Calendar.current
        cal.timeZone = settings.activeTimeZone
        let now = Date()
        return filteredItems().filter { $0.isOverdue(relativeTo: now, calendar: cal) }
    }

    func dotColors(on day: Date) -> [String] {
        var cal = Calendar.current
        cal.timeZone = settings.activeTimeZone
        let dayItems = items(on: day, calendar: cal).filter { !$0.isSpecialDay }
        var seen = Set<String>()
        var colors: [String] = []
        for item in dayItems {
            if !seen.contains(item.calendarColorHex) {
                seen.insert(item.calendarColorHex)
                colors.append(item.calendarColorHex)
            }
            if colors.count >= 4 { break }
        }
        return colors
    }

    func nextEventForMenuBar(now: Date = Date()) -> (item: CalendarItem, isOngoing: Bool)? {
        let cal = Calendar.current
        let candidates = filteredItems().filter {
            $0.kind == .event && !$0.isAllDay && !$0.isSpecialDay && !$0.isBirthday && $0.endDate > now
        }
        if let ongoing = candidates.first(where: { $0.startDate <= now && $0.endDate > now }) {
            return (ongoing, true)
        }
        if let upcoming = candidates.first(where: { $0.startDate > now && cal.isDate($0.startDate, inSameDayAs: now) }) {
            return (upcoming, false)
        }
        if let within24h = candidates.first(where: { $0.startDate > now && $0.startDate.timeIntervalSince(now) < 86400 }) {
            return (within24h, false)
        }
        return nil
    }

    func nextJoinableMeeting(now: Date = Date()) -> CalendarItem? {
        let cal = Calendar.current
        let joinables = filteredItems().filter {
            $0.kind == .event && $0.meetingLink != nil && $0.endDate > now && cal.isDate($0.startDate, inSameDayAs: now)
        }
        return joinables.first(where: { $0.startDate <= now && $0.endDate > now })
            ?? joinables.first(where: { $0.startDate > now })
    }

    func search(_ query: String) -> [CalendarItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }

        let dfMonth = DateFormatter()
        dfMonth.dateFormat = "MMMM"
        let dfYear = DateFormatter()
        dfYear.dateFormat = "yyyy"

        return filteredItems(respectingGroup: false).filter { item in
            if item.title.lowercased().contains(q) { return true }
            if item.notes?.lowercased().contains(q) == true { return true }
            if item.location?.lowercased().contains(q) == true { return true }
            if item.calendarTitle.lowercased().contains(q) { return true }
            if item.attendees.contains(where: { $0.name.lowercased().contains(q) }) { return true }
            if dfMonth.string(from: item.startDate).lowercased().hasPrefix(q) && q.count >= 3 { return true }
            if dfYear.string(from: item.startDate) == q { return true }
            return false
        }
    }

    // MARK: - Mutations + Undo

    func addItem(
        from parsed: ParsedQuickAdd,
        notes: String? = nil,
        inviteContacts: [ContactMatch] = [],
        preserveExactTitle: Bool = false
    ) async -> CalendarItem? {
        let combinedNotes = [parsed.notes, notes]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")

        let finalTitle = (isSampleMode || preserveExactTitle)
            ? parsed.title
            : Self.enrichedTitle(from: parsed, inviteContacts: inviteContacts)
        var finalNotes = combinedNotes
        let peopleDetails = Self.peopleNoteLines(from: parsed, inviteContacts: inviteContacts)
        if !peopleDetails.isEmpty && !isSampleMode {
            let line = "People: \(peopleDetails.joined(separator: ", "))"
            if !finalNotes.localizedCaseInsensitiveContains(line) {
                finalNotes = finalNotes.isEmpty ? line : "\(finalNotes)\n\(line)"
            }
        }

        if isSampleMode {
            let calMatch = matchCalendar(query: parsed.calendarQuery, kind: parsed.kind)
            let newItem = CalendarItem(
                id: "sample-\(UUID().uuidString)",
                kind: parsed.kind,
                title: finalTitle,
                startDate: parsed.startDate,
                endDate: parsed.endDate,
                isAllDay: parsed.isAllDay,
                calendarId: calMatch?.id ?? (parsed.kind == .event ? "sample-work" : "sample-rem"),
                calendarTitle: calMatch?.title ?? (parsed.kind == .event ? "Work" : "Reminders"),
                calendarColorHex: calMatch?.colorHex ?? (parsed.kind == .event ? "#BF5AF2" : "#FF9F0A"),
                location: parsed.locationQuery,
                notes: finalNotes.isEmpty ? nil : finalNotes,
                url: parsed.url,
                meetingLink: MeetingLinkDetector.detect(url: parsed.url, location: parsed.locationQuery, notes: finalNotes),
                attendees: inviteContacts.map { AttendeeInfo(name: $0.fullName, email: $0.email, status: .pending) },
                dueDate: parsed.kind == .reminder ? parsed.startDate : nil,
                recurrenceDescription: parsed.recurrence?.description,
                isRecurring: parsed.recurrence != nil,
                timeZoneIdentifier: parsed.timeZoneIdentifier
            )
            sampleItems.append(newItem)
            pushUndo(UndoEntry(message: "Added “\(newItem.title)”") { [weak self] in
                self?.sampleItems.removeAll { $0.id == newItem.id }
                await self?.refresh(anchorMonth: self?.visibleAnchorMonth ?? Date())
            })
            await refresh(anchorMonth: visibleAnchorMonth)
            return newItem
        }

        if parsed.kind == .event && hasCalendarAccess {
            let ev = EKEvent(eventStore: store)
            ev.title = finalTitle
            ev.startDate = parsed.startDate
            ev.endDate = parsed.endDate
            ev.isAllDay = parsed.isAllDay
            ev.location = parsed.locationQuery
            ev.notes = finalNotes.isEmpty ? nil : finalNotes
            ev.url = parsed.url
            if let tzId = parsed.timeZoneIdentifier, let tz = TimeZone(identifier: tzId) {
                ev.timeZone = tz
            }
            if let targetCal = targetEKSource(for: .event, query: parsed.calendarQuery, defaultCal: store.defaultCalendarForNewEvents) {
                ev.calendar = targetCal
                ensureSourceVisible(id: targetCal.calendarIdentifier)
            }
            if let rec = parsed.recurrence, let rule = makeEKRecurrence(rec) {
                ev.recurrenceRules = [rule]
            }
            if let alertOpt = parsed.alertSecondsBefore {
                if let sec = alertOpt {
                    ev.alarms = [EKAlarm(relativeOffset: -abs(sec))]
                } else {
                    ev.alarms = []
                }
            }
            do {
                try store.save(ev, span: .thisEvent, commit: true)
                let savedId = ev.eventIdentifier
                pushUndo(UndoEntry(message: "Added “\(ev.title ?? parsed.title)”") { [weak self] in
                    guard let self, let savedId, let toRemove = self.store.event(withIdentifier: savedId) else { return }
                    try? self.store.remove(toRemove, span: .thisEvent, commit: true)
                    await self.refresh(anchorMonth: self.visibleAnchorMonth)
                })
                await refresh(anchorMonth: visibleAnchorMonth)
                return convert(ev)
            } catch {
                return nil
            }
        } else if parsed.kind == .reminder && hasReminderAccess {
            let rem = EKReminder(eventStore: store)
            rem.title = finalTitle
            rem.notes = finalNotes.isEmpty ? nil : finalNotes
            rem.location = parsed.locationQuery
            rem.dueDateComponents = reminderDueDateComponents(for: parsed.startDate, isAllDay: parsed.isAllDay)
            if let targetList = targetEKSource(for: .reminder, query: parsed.calendarQuery, defaultCal: store.defaultCalendarForNewReminders()) {
                rem.calendar = targetList
                ensureSourceVisible(id: targetList.calendarIdentifier)
            }
            if let rec = parsed.recurrence, let rule = makeEKRecurrence(rec) {
                rem.recurrenceRules = [rule]
            }
            if let alertOpt = parsed.alertSecondsBefore, let sec = alertOpt {
                rem.alarms = [EKAlarm(relativeOffset: -abs(sec))]
            } else if parsed.alertSecondsBefore == nil {
                rem.alarms = [EKAlarm(absoluteDate: parsed.startDate)]
            }
            do {
                try store.save(rem, commit: true)
                let savedId = rem.calendarItemIdentifier
                pushUndo(UndoEntry(message: "Added “\(rem.title ?? parsed.title)”") { [weak self] in
                    guard let self, let item = self.store.calendarItem(withIdentifier: savedId) as? EKReminder else { return }
                    try? self.store.remove(item, commit: true)
                    await self.refresh(anchorMonth: self.visibleAnchorMonth)
                })
                await refresh(anchorMonth: visibleAnchorMonth)
                return convert(rem)
            } catch {
                return nil
            }
        }
        return nil
    }

    func applyPatch(_ patch: ParsedPatch, to item: CalendarItem, span: EKSpan = .thisEvent) async -> CalendarItem? {
        guard patch.hasChanges else { return item }
        let snapshot = item

        if isSampleMode {
            guard let idx = sampleItems.firstIndex(where: { $0.id == item.id }) else { return nil }
            var updated = sampleItems[idx]
            if let t = patch.newTitle { updated.title = t }
            if let s = patch.newStartDate {
                updated.startDate = s
                if updated.kind == .reminder { updated.dueDate = s }
            }
            if let e = patch.newEndDate { updated.endDate = e }
            if let ad = patch.newIsAllDay { updated.isAllDay = ad }
            if let loc = patch.newLocation { updated.location = loc }
            if let calQ = patch.newCalendarQuery, let match = matchCalendar(query: calQ, kind: item.kind) {
                updated.calendarId = match.id
                updated.calendarTitle = match.title
                updated.calendarColorHex = match.colorHex
            }
            if let recOpt = patch.newRecurrence {
                updated.recurrenceDescription = recOpt?.description
                updated.isRecurring = recOpt != nil
            }
            sampleItems[idx] = updated
            pushUndo(UndoEntry(message: "Updated “\(updated.title)”") { [weak self] in
                guard let self, let i = self.sampleItems.firstIndex(where: { $0.id == snapshot.id }) else { return }
                self.sampleItems[i] = snapshot
                await self.refresh(anchorMonth: self.visibleAnchorMonth)
            })
            await refresh(anchorMonth: visibleAnchorMonth)
            return updated
        }

        if item.kind == .event, let ev = ekEvent(matching: item) {
            let oldTitle = ev.title
            let oldStart = ev.startDate
            let oldEnd = ev.endDate
            let oldAllDay = ev.isAllDay
            let oldLocation = ev.location
            let oldCal = ev.calendar
            let oldRules = ev.recurrenceRules
            let oldAlarms = ev.alarms

            if let t = patch.newTitle { ev.title = t }
            if let s = patch.newStartDate { ev.startDate = s }
            if let e = patch.newEndDate { ev.endDate = e }
            if let ad = patch.newIsAllDay { ev.isAllDay = ad }
            if let loc = patch.newLocation { ev.location = loc }
            if let calQ = patch.newCalendarQuery, let targetCal = findEKCalendar(query: calQ) {
                ev.calendar = targetCal
            }
            if let recOpt = patch.newRecurrence {
                if let spec = recOpt, let rule = makeEKRecurrence(spec) {
                    ev.recurrenceRules = [rule]
                } else {
                    ev.recurrenceRules = nil
                }
            }
            if let alertOpt = patch.newAlertSecondsBefore {
                ev.alarms = alertOpt.map { [EKAlarm(relativeOffset: -abs($0))] } ?? []
            }
            do {
                try store.save(ev, span: span, commit: true)
                let id = ev.eventIdentifier
                let newStart = ev.startDate ?? snapshot.startDate
                pushUndo(UndoEntry(message: "Updated “\(ev.title ?? snapshot.title)”") { [weak self] in
                    guard let self, let id else { return }
                    let target = self.ekEvent(id: id, near: newStart) ?? self.store.event(withIdentifier: id)
                    guard let target else { return }
                    target.title = oldTitle
                    target.startDate = oldStart
                    target.endDate = oldEnd
                    target.isAllDay = oldAllDay
                    target.location = oldLocation
                    target.calendar = oldCal
                    target.recurrenceRules = oldRules
                    target.alarms = oldAlarms
                    try? self.store.save(target, span: span, commit: true)
                    await self.refresh(anchorMonth: self.visibleAnchorMonth)
                })
                await refresh(anchorMonth: visibleAnchorMonth)
                return convert(ev)
            } catch {
                return nil
            }
        } else if item.kind == .reminder, let rem = store.calendarItem(withIdentifier: item.id) as? EKReminder {
            let oldTitle = rem.title
            let oldDue = rem.dueDateComponents
            let oldLocation = rem.location
            let oldCal = rem.calendar
            let oldRules = rem.recurrenceRules

            if let t = patch.newTitle { rem.title = t }
            if patch.newStartDate != nil || patch.newIsAllDay != nil {
                rem.dueDateComponents = reminderDueDateComponents(
                    for: patch.newStartDate ?? item.startDate,
                    isAllDay: patch.newIsAllDay ?? item.isAllDay
                )
            }
            if let loc = patch.newLocation { rem.location = loc }
            if let calQ = patch.newCalendarQuery, let list = findEKReminderList(query: calQ) {
                rem.calendar = list
            }
            if let recOpt = patch.newRecurrence {
                if let spec = recOpt, let rule = makeEKRecurrence(spec) {
                    rem.recurrenceRules = [rule]
                } else {
                    rem.recurrenceRules = nil
                }
            }
            do {
                try store.save(rem, commit: true)
                let id = rem.calendarItemIdentifier
                pushUndo(UndoEntry(message: "Updated “\(rem.title ?? snapshot.title)”") { [weak self] in
                    guard let self, let target = self.store.calendarItem(withIdentifier: id) as? EKReminder else { return }
                    target.title = oldTitle
                    target.dueDateComponents = oldDue
                    target.location = oldLocation
                    target.calendar = oldCal
                    target.recurrenceRules = oldRules
                    try? self.store.save(target, commit: true)
                    await self.refresh(anchorMonth: self.visibleAnchorMonth)
                })
                await refresh(anchorMonth: visibleAnchorMonth)
                return convert(rem)
            } catch {
                return nil
            }
        }
        return nil
    }

    func updateItemFields(
        _ item: CalendarItem,
        title: String,
        location: String?,
        notes: String?,
        span: EKSpan = .thisEvent
    ) async {
        if isSampleMode {
            guard let idx = sampleItems.firstIndex(where: { $0.id == item.id }) else { return }
            let snapshot = sampleItems[idx]
            sampleItems[idx].title = title
            sampleItems[idx].location = location
            sampleItems[idx].notes = notes
            sampleItems[idx].attachments = MeetingLinkDetector.extractAttachments(from: notes)
            sampleItems[idx].meetingLink = MeetingLinkDetector.detect(url: sampleItems[idx].url, location: location, notes: notes)
            pushUndo(UndoEntry(message: "Saved “\(title)”") { [weak self] in
                guard let self, let i = self.sampleItems.firstIndex(where: { $0.id == snapshot.id }) else { return }
                self.sampleItems[i] = snapshot
                await self.refresh(anchorMonth: self.visibleAnchorMonth)
            })
            await refresh(anchorMonth: visibleAnchorMonth)
            return
        }

        if item.kind == .event, let ev = ekEvent(matching: item) {
            let oldTitle = ev.title
            let oldLoc = ev.location
            let oldNotes = ev.notes
            ev.title = title
            ev.location = location
            ev.notes = notes
            try? store.save(ev, span: span, commit: true)
            let id = ev.eventIdentifier
            pushUndo(UndoEntry(message: "Saved “\(title)”") { [weak self] in
                guard let self, let id else { return }
                let target = self.ekEvent(id: id, near: item.startDate) ?? self.store.event(withIdentifier: id)
                guard let target else { return }
                target.title = oldTitle
                target.location = oldLoc
                target.notes = oldNotes
                try? self.store.save(target, span: span, commit: true)
                await self.refresh(anchorMonth: self.visibleAnchorMonth)
            })
            await refresh(anchorMonth: visibleAnchorMonth)
        } else if item.kind == .reminder, let rem = store.calendarItem(withIdentifier: item.id) as? EKReminder {
            let oldTitle = rem.title
            let oldLoc = rem.location
            let oldNotes = rem.notes
            rem.title = title
            rem.location = location
            rem.notes = notes
            try? store.save(rem, commit: true)
            let id = rem.calendarItemIdentifier
            pushUndo(UndoEntry(message: "Saved “\(title)”") { [weak self] in
                guard let self, let target = self.store.calendarItem(withIdentifier: id) as? EKReminder else { return }
                target.title = oldTitle
                target.location = oldLoc
                target.notes = oldNotes
                try? self.store.save(target, commit: true)
                await self.refresh(anchorMonth: self.visibleAnchorMonth)
            })
            await refresh(anchorMonth: visibleAnchorMonth)
        }
    }

    func toggleReminderCompleted(_ item: CalendarItem) async {
        guard item.kind == .reminder else { return }
        let newState = !item.isCompleted

        if isSampleMode {
            guard let idx = sampleItems.firstIndex(where: { $0.id == item.id }) else { return }
            sampleItems[idx].isCompleted = newState
            pushUndo(UndoEntry(message: newState ? "Completed “\(item.title)”" : "Reopened “\(item.title)”") { [weak self] in
                guard let self, let i = self.sampleItems.firstIndex(where: { $0.id == item.id }) else { return }
                self.sampleItems[i].isCompleted = !newState
                await self.refresh(anchorMonth: self.visibleAnchorMonth)
            })
            await refresh(anchorMonth: visibleAnchorMonth)
            return
        }

        guard let rem = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        if let idx = allItems.firstIndex(where: { $0.id == item.id }) {
            allItems[idx].isCompleted = newState
        }
        rem.isCompleted = newState
        rem.completionDate = newState ? Date() : nil
        try? store.save(rem, commit: true)
        let id = rem.calendarItemIdentifier
        pushUndo(UndoEntry(message: newState ? "Completed “\(item.title)”" : "Reopened “\(item.title)”") { [weak self] in
            guard let self, let target = self.store.calendarItem(withIdentifier: id) as? EKReminder else { return }
            target.isCompleted = !newState
            target.completionDate = !newState ? Date() : nil
            try? self.store.save(target, commit: true)
            await self.refresh(anchorMonth: self.visibleAnchorMonth)
        })
        await refresh(anchorMonth: visibleAnchorMonth)
    }

    func snoozeReminder(_ item: CalendarItem, option: SnoozeOption) async {
        guard item.kind == .reminder else { return }
        let newDue = option.targetDate()
        let df = DateFormatter()
        df.dateStyle = .none
        df.timeStyle = .short
        let patch = ParsedPatch(newStartDate: newDue, diffLines: [])
        _ = await applyPatch(patch, to: item)
        undoBannerMessage = "Snoozed “\(item.title)” to \(option.rawValue.lowercased())"
    }

    func moveItem(_ item: CalendarItem, toDay targetDay: Date, span: EKSpan = .thisEvent) async {
        guard !item.isSpecialDay && !item.isBirthday else { return }
        let cal = Calendar.current
        let dayComps = cal.dateComponents([.year, .month, .day], from: targetDay)
        var startComps = cal.dateComponents([.hour, .minute, .second], from: item.startDate)
        startComps.year = dayComps.year
        startComps.month = dayComps.month
        startComps.day = dayComps.day
        guard let newStart = cal.date(from: startComps) else { return }
        let newEnd = newStart.addingTimeInterval(item.duration)
        let patch = ParsedPatch(newStartDate: newStart, newEndDate: newEnd)
        _ = await applyPatch(patch, to: item, span: span)
        undoBannerMessage = "Moved “\(item.title)”"
    }

    func deleteItem(_ item: CalendarItem, span: EKSpan = .thisEvent) async {
        guard !item.isSpecialDay && !item.isBirthday else { return }
        if isSampleMode {
            guard let idx = sampleItems.firstIndex(where: { $0.id == item.id }) else { return }
            let removed = sampleItems.remove(at: idx)
            pushUndo(UndoEntry(message: "Deleted “\(removed.title)”") { [weak self] in
                self?.sampleItems.append(removed)
                await self?.refresh(anchorMonth: self?.visibleAnchorMonth ?? Date())
            })
            await refresh(anchorMonth: visibleAnchorMonth)
            return
        }

        if item.kind == .event, let ev = ekEvent(matching: item) {
            let title = ev.title ?? item.title
            let start = ev.startDate
            let end = ev.endDate
            let allDay = ev.isAllDay
            let loc = ev.location
            let notes = ev.notes
            let cal = ev.calendar
            let rules = (span == .futureEvents) ? ev.recurrenceRules : nil
            try? store.remove(ev, span: span, commit: true)
            pushUndo(UndoEntry(message: "Deleted “\(title)”") { [weak self] in
                guard let self else { return }
                let restored = EKEvent(eventStore: self.store)
                restored.title = title
                restored.startDate = start
                restored.endDate = end
                restored.isAllDay = allDay
                restored.location = loc
                restored.notes = notes
                restored.calendar = cal
                restored.recurrenceRules = rules
                try? self.store.save(restored, span: span, commit: true)
                await self.refresh(anchorMonth: self.visibleAnchorMonth)
            })
            await refresh(anchorMonth: visibleAnchorMonth)
        } else if item.kind == .reminder, let rem = store.calendarItem(withIdentifier: item.id) as? EKReminder {
            let title = rem.title ?? item.title
            let due = rem.dueDateComponents
            let loc = rem.location
            let notes = rem.notes
            let cal = rem.calendar
            try? store.remove(rem, commit: true)
            pushUndo(UndoEntry(message: "Deleted “\(title)”") { [weak self] in
                guard let self else { return }
                let restored = EKReminder(eventStore: self.store)
                restored.title = title
                restored.dueDateComponents = due
                restored.location = loc
                restored.notes = notes
                restored.calendar = cal
                try? self.store.save(restored, commit: true)
                await self.refresh(anchorMonth: self.visibleAnchorMonth)
            })
            await refresh(anchorMonth: visibleAnchorMonth)
        }
    }

    func duplicateAsOppositeKind(_ item: CalendarItem) async {
        let targetKind: ItemKind = item.kind == .event ? .reminder : .event
        let parsed = ParsedQuickAdd(
            kind: targetKind,
            title: item.title,
            startDate: item.startDate,
            endDate: targetKind == .event ? item.startDate.addingTimeInterval(3600) : item.startDate,
            isAllDay: targetKind == .event ? item.isAllDay : false,
            locationQuery: item.location,
            notes: item.notes,
            url: item.url
        )
        _ = await addItem(from: parsed)
    }

    func respondToInvitation(_ item: CalendarItem, status: InvitationStatus) async {
        if isSampleMode {
            if let idx = sampleItems.firstIndex(where: { $0.id == item.id }) {
                sampleItems[idx].selfInvitationStatus = status
                await refresh(anchorMonth: visibleAnchorMonth)
            }
            return
        }

        let ekStatus: EKParticipantStatus
        switch status {
        case .accepted: ekStatus = .accepted
        case .tentative: ekStatus = .tentative
        case .declined: ekStatus = .declined
        default: ekStatus = .pending
        }

        if let idx = allItems.firstIndex(where: { $0.id == item.id }) {
            allItems[idx].selfInvitationStatus = status
        }

        if let ev = ekEvent(matching: item) {
            let canModify = (ev.value(forKey: "allowsParticipationStatusModifications") as? Bool) ?? true
            if canModify, ev.responds(to: NSSelectorFromString("setParticipationStatus:")) {
                ev.setValue(NSNumber(value: ekStatus.rawValue), forKey: "participationStatus")
                do {
                    try store.save(ev, span: .thisEvent, commit: true)
                    let label = status == .accepted ? "Accepted" : (status == .tentative ? "Replied Maybe to" : "Declined")
                    undoBannerMessage = "\(label) “\(item.title)”"
                    await refresh(anchorMonth: visibleAnchorMonth)
                    return
                } catch {
                    undoBannerMessage = "Could not save reply: \(error.localizedDescription)"
                }
            }
        }
        await refresh(anchorMonth: visibleAnchorMonth)
    }

    private func reminderDueDateComponents(for date: Date, isAllDay: Bool) -> DateComponents {
        var calendar = Calendar.current
        if isAllDay { calendar.timeZone = settings.activeTimeZone }
        let fields: Set<Calendar.Component> = isAllDay ? [.year, .month, .day] : [.year, .month, .day, .hour, .minute]
        return calendar.dateComponents(fields, from: date)
    }

    func attachFile(url: URL, to item: CalendarItem) async {
        var destinationURL = url
        // Copy into iCloud Drive/Pronto if available so links sync to iPhone/iPad
        let iCloudDocs = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/Pronto")
        if FileManager.default.fileExists(atPath: iCloudDocs.deletingLastPathComponent().path) {
            try? FileManager.default.createDirectory(at: iCloudDocs, withIntermediateDirectories: true)
            var target = iCloudDocs.appendingPathComponent(url.lastPathComponent)
            if url != target {
                if FileManager.default.fileExists(atPath: target.path) {
                    let renamed = "\(url.deletingPathExtension().lastPathComponent)-\(UUID().uuidString)"
                    target = iCloudDocs.appendingPathComponent(renamed)
                    if !url.pathExtension.isEmpty { target.appendPathExtension(url.pathExtension) }
                }
                if (try? FileManager.default.copyItem(at: url, to: target)) != nil {
                    destinationURL = target
                }
            }
        }
        let line = "\(url.lastPathComponent): \(destinationURL.absoluteString)"
        let existingNotes = item.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let newNotes: String
        if existingNotes.isEmpty {
            newNotes = "Docs:\n\(line)"
        } else if existingNotes.contains("Docs:") {
            newNotes = "\(existingNotes)\n\(line)"
        } else {
            newNotes = "\(existingNotes)\n\nDocs:\n\(line)"
        }
        await updateItemFields(item, title: item.title, location: item.location, notes: newNotes)
    }

    func undoLastAction() async {
        guard let entry = undoStack.popLast() else { return }
        undoBannerMessage = nil
        await entry.undo()
    }

    private func pushUndo(_ entry: UndoEntry) {
        undoStack.append(entry)
        if undoStack.count > 12 {
            undoStack.removeFirst(undoStack.count - 12)
        }
        undoBannerMessage = entry.message
    }

    // MARK: - EventKit Helpers

    private func ekEvent(matching item: CalendarItem) -> EKEvent? {
        ekEvent(id: item.id, near: item.startDate) ?? store.event(withIdentifier: item.id)
    }

    private func ekEvent(id: String, near startDate: Date) -> EKEvent? {
        let pred = store.predicateForEvents(
            withStart: startDate.addingTimeInterval(-90),
            end: startDate.addingTimeInterval(90),
            calendars: nil
        )
        return store.events(matching: pred).first { ev in
            ev.eventIdentifier == id && abs((ev.startDate?.timeIntervalSince(startDate) ?? .greatestFiniteMagnitude)) < 2.0
        }
    }

    private func fetchReminders(in calendars: [EKCalendar], from start: Date, to end: Date) async -> [EKReminder] {
        // Fetch only incomplete reminders + reminders completed within the visible window (never entire history)
        let incomplete: [EKReminder] = await withCheckedContinuation { continuation in
            let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: calendars)
            store.fetchReminders(matching: pred) { reminders in
                continuation.resume(returning: reminders ?? [])
            }
        }
        let completed: [EKReminder] = await withCheckedContinuation { continuation in
            let pred = store.predicateForCompletedReminders(withCompletionDateStarting: start, ending: end, calendars: calendars)
            store.fetchReminders(matching: pred) { reminders in
                continuation.resume(returning: reminders ?? [])
            }
        }
        return incomplete + completed
    }

    private func convert(_ ev: EKEvent) -> CalendarItem {
        let attendees: [AttendeeInfo] = (ev.attendees ?? []).map { p in
            AttendeeInfo(
                name: p.name ?? p.url.absoluteString.replacingOccurrences(of: "mailto:", with: ""),
                email: p.url.absoluteString.replacingOccurrences(of: "mailto:", with: ""),
                status: mapStatus(p.participantStatus),
                isCurrentUser: p.isCurrentUser
            )
        }
        let isSelfOrganizer = ev.organizer?.isCurrentUser ?? false
        let allowsReply = (ev.value(forKey: "allowsParticipationStatusModifications") as? Bool) ?? false
        let rawPartStatus = (ev.value(forKey: "participationStatus") as? Int).flatMap(EKParticipantStatus.init(rawValue:))
        let attendeeSelfStatus = attendees.first(where: { $0.isCurrentUser })?.status
        let selfStatus: InvitationStatus
        if isSelfOrganizer && !allowsReply {
            selfStatus = .none
        } else {
            selfStatus = rawPartStatus.map(mapStatus) ?? attendeeSelfStatus ?? .none
        }
        let alertOffsets = (ev.alarms ?? []).map { -$0.relativeOffset }
        let recDesc = ev.recurrenceRules?.first.map { describeRecurrence($0) }

        return CalendarItem(
            id: ev.eventIdentifier ?? UUID().uuidString,
            externalIdentifier: ev.calendarItemExternalIdentifier,
            kind: .event,
            title: ev.title ?? "Untitled Event",
            startDate: ev.startDate,
            endDate: ev.endDate,
            isAllDay: ev.isAllDay,
            calendarId: ev.calendar.calendarIdentifier,
            calendarTitle: ev.calendar.title,
            calendarColorHex: ev.calendar.color?.hexString ?? "#0A84FF",
            location: ev.location,
            notes: ev.notes,
            url: ev.url,
            meetingLink: MeetingLinkDetector.detect(url: ev.url, location: ev.location, notes: ev.notes),
            attendees: attendees,
            organizerName: (isSelfOrganizer && !allowsReply) ? nil : ev.organizer?.name,
            selfInvitationStatus: selfStatus,
            alertOffsets: alertOffsets,
            recurrenceDescription: recDesc,
            isRecurring: !(ev.recurrenceRules?.isEmpty ?? true),
            timeZoneIdentifier: ev.timeZone?.identifier,
            isBirthday: ev.calendar.type == .birthday,
            attachments: MeetingLinkDetector.extractAttachments(from: ev.notes)
        )
    }

    private func convert(_ rem: EKReminder) -> CalendarItem {
        let dueDate = rem.dueDateComponents?.date ?? rem.startDateComponents?.date ?? Date()
        let alertOffsets = (rem.alarms ?? []).map { -$0.relativeOffset }
        let recDesc = rem.recurrenceRules?.first.map { describeRecurrence($0) }
        return CalendarItem(
            id: rem.calendarItemIdentifier,
            externalIdentifier: rem.calendarItemExternalIdentifier,
            kind: .reminder,
            title: rem.title ?? "Untitled Reminder",
            startDate: dueDate,
            endDate: dueDate,
            isAllDay: rem.dueDateComponents?.hour == nil,
            calendarId: rem.calendar.calendarIdentifier,
            calendarTitle: rem.calendar.title,
            calendarColorHex: rem.calendar.color?.hexString ?? "#FF9F0A",
            location: rem.location,
            notes: rem.notes,
            url: rem.url,
            meetingLink: MeetingLinkDetector.detect(url: rem.url, location: rem.location, notes: rem.notes),
            isCompleted: rem.isCompleted,
            dueDate: rem.dueDateComponents?.date,
            priority: rem.priority,
            alertOffsets: alertOffsets,
            recurrenceDescription: recDesc,
            isRecurring: !(rem.recurrenceRules?.isEmpty ?? true),
            attachments: MeetingLinkDetector.extractAttachments(from: rem.notes)
        )
    }

    private func mapStatus(_ status: EKParticipantStatus) -> InvitationStatus {
        switch status {
        case .pending: return .pending
        case .accepted: return .accepted
        case .tentative: return .tentative
        case .declined: return .declined
        default: return .none
        }
    }

    private func describeRecurrence(_ rule: EKRecurrenceRule) -> String {
        let interval = rule.interval
        switch rule.frequency {
        case .daily: return interval == 1 ? "Every day" : "Every \(interval) days"
        case .weekly:
            if let days = rule.daysOfTheWeek, days.count == 5 { return "Every weekday" }
            return interval == 1 ? "Every week" : "Every \(interval) weeks"
        case .monthly: return interval == 1 ? "Every month" : "Every \(interval) months"
        case .yearly: return interval == 1 ? "Every year" : "Every \(interval) years"
        @unknown default: return "Repeats"
        }
    }

    private func makeEKRecurrence(_ spec: RecurrenceSpec) -> EKRecurrenceRule? {
        let freq: EKRecurrenceFrequency
        switch spec.frequency {
        case .daily: freq = .daily
        case .weekly: freq = .weekly
        case .monthly: freq = .monthly
        case .yearly: freq = .yearly
        }
        let days: [EKRecurrenceDayOfWeek]? = spec.daysOfWeek.isEmpty ? nil : spec.daysOfWeek.compactMap { wd in
            guard let ekWD = EKWeekday(rawValue: wd) else { return nil }
            return EKRecurrenceDayOfWeek(ekWD)
        }
        return EKRecurrenceRule(recurrenceWith: freq, interval: spec.interval, daysOfTheWeek: days, daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil)
    }

    static func enrichedTitle(from parsed: ParsedQuickAdd, inviteContacts: [ContactMatch] = []) -> String {
        let names = inviteContacts.isEmpty
            ? parsed.personQueries.filter(\.shouldInvite).map(\.query)
            : inviteContacts.map(\.fullName)
        let missing = names.filter { name in
            !name.isEmpty && !parsed.title.localizedCaseInsensitiveContains(name)
        }
        guard !missing.isEmpty else { return parsed.title }
        let suffix = missing.joined(separator: ", ")
        let lowerTitle = parsed.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lastWord = lowerTitle.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
        let directVerbs: Set<String> = ["call", "meet", "text", "email", "ping", "ask", "message", "dm", "visit", "see", "pay", "with"]
        let directPhrases = ["wake up", "pick up", "drop off", "check on", "look after"]
        if directVerbs.contains(lastWord) || directPhrases.contains(where: { lowerTitle.hasSuffix($0) }) {
            return "\(parsed.title) \(suffix)"
        }
        return "\(parsed.title) with \(suffix)"
    }

    private static func peopleNoteLines(from parsed: ParsedQuickAdd, inviteContacts: [ContactMatch]) -> [String] {
        if !inviteContacts.isEmpty {
            return inviteContacts.map { c in
                if let email = c.email, !email.isEmpty {
                    return "\(c.fullName) <\(email)>"
                }
                return c.fullName
            }
        }
        return parsed.personQueries.filter(\.shouldInvite).map(\.query)
    }

    func resolvedTargetCalendarInfo(query: String?, kind: ItemKind) -> CalendarSourceInfo? {
        if isSampleMode {
            return matchCalendar(query: query, kind: kind)
        }
        let entityType: EKEntityType = (kind == .event) ? .event : .reminder
        let def = (kind == .event) ? store.defaultCalendarForNewEvents : store.defaultCalendarForNewReminders()
        guard let ekCal = targetEKSource(for: entityType, query: query, defaultCal: def) else {
            return matchCalendar(query: query, kind: kind)
        }
        let pool = (kind == .event) ? calendars : reminderLists
        return pool.first(where: { $0.id == ekCal.calendarIdentifier }) ?? matchCalendar(query: query, kind: kind)
    }

    private func targetEKSource(for entityType: EKEntityType, query: String?, defaultCal: EKCalendar?) -> EKCalendar? {
        let editable = store.calendars(for: entityType).filter { $0.allowsContentModifications }
        if let q = query?.lowercased(), !q.isEmpty {
            return editable.first(where: { $0.title.lowercased() == q })
                ?? editable.first(where: { $0.title.lowercased().contains(q) })
                ?? defaultCal
                ?? editable.first
        }
        let isEvent = (entityType == .event)
        if let def = defaultCal, def.allowsContentModifications, settings.isSourceVisible(id: def.calendarIdentifier, isEvent: isEvent) {
            return def
        }
        if let firstVisible = editable.first(where: { settings.isSourceVisible(id: $0.calendarIdentifier, isEvent: isEvent) }) {
            return firstVisible
        }
        return defaultCal ?? editable.first
    }

    private func ensureSourceVisible(id: String) {
        if settings.activeGroup == nil && settings.hiddenCalendarIds.contains(id) {
            var updated = settings.hiddenCalendarIds
            updated.remove(id)
            settings.hiddenCalendarIds = updated
        }
    }

    private func findEKCalendar(query: String?) -> EKCalendar? {
        guard let q = query?.lowercased(), !q.isEmpty else { return nil }
        let editable = store.calendars(for: .event).filter { $0.allowsContentModifications }
        return editable.first(where: { $0.title.lowercased() == q })
            ?? editable.first(where: { $0.title.lowercased().contains(q) })
    }

    private func findEKReminderList(query: String?) -> EKCalendar? {
        guard let q = query?.lowercased(), !q.isEmpty else { return nil }
        let editable = store.calendars(for: .reminder).filter { $0.allowsContentModifications }
        return editable.first(where: { $0.title.lowercased() == q })
            ?? editable.first(where: { $0.title.lowercased().contains(q) })
    }

    private func matchCalendar(query: String?, kind: ItemKind) -> CalendarSourceInfo? {
        let pool = kind == .event ? calendars : reminderLists
        guard let q = query?.lowercased(), !q.isEmpty else { return pool.first }
        return pool.first(where: { $0.title.lowercased() == q })
            ?? pool.first(where: { $0.title.lowercased().contains(q) })
    }

    private func sortItems(_ items: [CalendarItem]) -> [CalendarItem] {
        items.sorted { a, b in
            if a.startDate != b.startDate { return a.startDate < b.startDate }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
    }

    private func sortAgendaItems(_ items: [CalendarItem], forDay day: Date, calendar: Calendar) -> [CalendarItem] {
        let now = Date()
        return items.sorted { a, b in
            let aOverdue = a.isOverdue(relativeTo: now, calendar: calendar)
            let bOverdue = b.isOverdue(relativeTo: now, calendar: calendar)
            if aOverdue != bOverdue { return aOverdue }
            if a.isAllDay != b.isAllDay { return a.isAllDay }
            if a.startDate != b.startDate { return a.startDate < b.startDate }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
    }

    // MARK: - Rich Sample Mode (until user grants Calendar/Reminders access)

    private func loadSampleDataIfNeeded() {
        guard sampleItems.isEmpty else { return }
        calendars = [
            CalendarSourceInfo(id: "sample-work", title: "Work", accountTitle: "iCloud", colorHex: "#BF5AF2", kind: .event),
            CalendarSourceInfo(id: "sample-home", title: "Home", accountTitle: "iCloud", colorHex: "#30D158", kind: .event),
            CalendarSourceInfo(id: "sample-travel", title: "Travel", accountTitle: "Google", colorHex: "#0A84FF", kind: .event)
        ]
        reminderLists = [
            CalendarSourceInfo(id: "sample-rem", title: "Reminders", accountTitle: "iCloud", colorHex: "#FF9F0A", kind: .reminder)
        ]

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today)!
        let inTwoDays = cal.date(byAdding: .day, value: 2, to: today)!

        func at(_ day: Date, _ h: Int, _ m: Int = 0) -> Date {
            cal.date(bySettingHour: h, minute: m, second: 0, of: day) ?? day
        }

        let nextHalfHour = Date().addingTimeInterval(600)
        sampleItems = [
            CalendarItem(
                id: "sample-overdue",
                kind: .reminder,
                title: "Send quarterly invoice",
                startDate: at(yesterday, 16, 0),
                endDate: at(yesterday, 16, 0),
                calendarId: "sample-rem",
                calendarTitle: "Reminders",
                calendarColorHex: "#FF9F0A",
                notes: "Include PO #4812",
                dueDate: at(yesterday, 16, 0)
            ),
            CalendarItem(
                id: "sample-1",
                kind: .event,
                title: "Design review",
                startDate: nextHalfHour,
                endDate: nextHalfHour.addingTimeInterval(1800),
                calendarId: "sample-work",
                calendarTitle: "Work",
                calendarColorHex: "#BF5AF2",
                location: "https://zoom.us/j/987654321",
                notes: "Walk through popover transitions & quick add polish.",
                meetingLink: MeetingLink(provider: "Zoom", url: URL(string: "https://zoom.us/j/987654321")!),
                attendees: [AttendeeInfo(name: "Gaile Alves", email: "gaile@example.com", status: .accepted)]
            ),
            CalendarItem(
                id: "sample-2",
                kind: .event,
                title: "Housewarming",
                startDate: at(today, 19, 0),
                endDate: at(today, 22, 0),
                calendarId: "sample-home",
                calendarTitle: "Home",
                calendarColorHex: "#30D158",
                location: "24 Rua da Prata, Lisbon",
                organizerName: "Sam Carter",
                selfInvitationStatus: .pending
            ),
            CalendarItem(
                id: "sample-3",
                kind: .reminder,
                title: "Water the plants",
                startDate: at(today, 18, 0),
                endDate: at(today, 18, 0),
                calendarId: "sample-rem",
                calendarTitle: "Reminders",
                calendarColorHex: "#FF9F0A",
                dueDate: at(today, 18, 0),
                recurrenceDescription: "Every week",
                isRecurring: true
            ),
            CalendarItem(
                id: "sample-4",
                kind: .event,
                title: "Dentist",
                startDate: at(tomorrow, 15, 0),
                endDate: at(tomorrow, 15, 45),
                calendarId: "sample-home",
                calendarTitle: "Home",
                calendarColorHex: "#30D158",
                location: "Downtown Dental Clinic",
                notes: "Arrive 10 min early."
            ),
            CalendarItem(
                id: "sample-5",
                kind: .event,
                title: "Flight to Lisbon",
                startDate: at(inTwoDays, 9, 40),
                endDate: at(inTwoDays, 12, 10),
                calendarId: "sample-travel",
                calendarTitle: "Travel",
                calendarColorHex: "#0A84FF",
                location: "Humberto Delgado Airport",
                notes: "TP 1353 · bag drop closes 40 min before\n\nDocs:\nBoarding pass.pdf: https://www.icloud.com/iclouddrive/sample-pass",
                timeZoneIdentifier: "Europe/Lisbon",
                attachments: [AttachmentRef(title: "Boarding pass.pdf", url: URL(string: "https://www.icloud.com/iclouddrive/sample-pass")!)]
            )
        ]
    }
}

private extension NSColor {
    var hexString: String {
        guard let rgb = usingColorSpace(.sRGB) else { return "#0A84FF" }
        let r = Int(round(rgb.redComponent * 255))
        let g = Int(round(rgb.greenComponent * 255))
        let b = Int(round(rgb.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
