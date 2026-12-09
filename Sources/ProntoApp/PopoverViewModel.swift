import AppKit
import Foundation
import ProntoCore

struct AutocompleteOption: Identifiable, Equatable {
    enum Kind: Equatable {
        case calendar(CalendarSourceInfo)
        case contact(ContactMatch)
    }
    let id: String
    let displayTitle: String
    let subtitle: String?
    let colorHex: String?
    let replacementToken: String
    let kind: Kind
}

@MainActor
final class PopoverViewModel {
    let eventKit: EventKitManager
    let contacts: ContactsService
    let settings: AppSettings

    var selectedDate: Date = Date()
    var displayedMonth: Date = Date()
    var quickAddText: String = "" {
        didSet {
            if quickAddText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                resetDraftOverrides()
            } else if oldValue != quickAddText {
                customDraftTitle = nil
            }
            recomputeDraft()
        }
    }
    var quickAddNotes: String = ""
    var overrideKind: ItemKind? {
        didSet { recomputeDraft() }
    }
    var customDraftTitle: String?
    var customDraftStartDate: Date?
    var customDraftEndDate: Date?
    var customDraftIsAllDay: Bool?
    var customDraftCalendarQuery: String?
    var customDraftRecurrence: RecurrenceSpec??
    var inviteToggles: [String: Bool] = [:]
    var draftPreview: ParsedQuickAdd?
    var importedScreenshotDraft: ParsedQuickAdd?

    var selectedItem: CalendarItem?
    var changeText: String = "" {
        didSet { recomputePatch() }
    }
    var patchPreview: ParsedPatch?

    var showHelpCheatSheet: Bool = false
    var showJumpToDate: Bool = false
    var isSearchMode: Bool = false
    var searchText: String = ""
    var isParsingScreenshot: Bool = false
    var statusNotice: String? {
        didSet { NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil) }
    }
    var confirmDeleteItem: CalendarItem?
    var focusQuickAddTick: Int = 0
    var focusNotesTick: Int = 0
    var focusSearchTick: Int = 0
    var highlightedAgendaIndex: Int?

    private let parser = NaturalLanguageParser()
    private var noticeTask: Task<Void, Never>?

    init(eventKit: EventKitManager, contacts: ContactsService, settings: AppSettings) {
        self.eventKit = eventKit
        self.contacts = contacts
        self.settings = settings
    }

    var activeCalendar: Calendar {
        var cal = Calendar.current
        cal.timeZone = settings.activeTimeZone
        return cal
    }

    var dayItems: [CalendarItem] {
        eventKit.items(on: selectedDate, calendar: activeCalendar)
    }

    var overdueRemindersOnToday: [CalendarItem] {
        guard activeCalendar.isDateInToday(selectedDate) else { return [] }
        return eventKit.overdueReminders(calendar: activeCalendar)
    }

    var searchResults: [CalendarItem] {
        eventKit.search(searchText)
    }

    var autocompleteOptions: [AutocompleteOption] {
        let text = quickAddText
        guard !text.isEmpty else { return [] }

        // Check trailing /token
        if let range = text.range(of: #"(?:^|\s)/([A-Za-z0-9_-]*)$"#, options: .regularExpression) {
            let token = String(text[range]).trimmingCharacters(in: .whitespaces).dropFirst()
            let query = String(token).lowercased()
            let pool = (draftPreview?.kind == .reminder) ? eventKit.reminderLists : eventKit.calendars
            return pool.filter { query.isEmpty || $0.title.lowercased().contains(query) }
                .prefix(6)
                .map { cal in
                    AutocompleteOption(
                        id: "cal-\(cal.id)",
                        displayTitle: cal.title,
                        subtitle: cal.accountTitle,
                        colorHex: cal.colorHex,
                        replacementToken: "/\(cal.title.replacingOccurrences(of: " ", with: ""))",
                        kind: .calendar(cal)
                    )
                }
        }

        // Check trailing @token
        if let range = text.range(of: #"(?:^|\s)@([A-Za-z0-9._'-]*)$"#, options: .regularExpression) {
            let token = String(text[range]).trimmingCharacters(in: .whitespaces).dropFirst()
            return contacts.search(String(token), limit: 6).map { person in
                AutocompleteOption(
                    id: "person-\(person.id)",
                    displayTitle: person.fullName,
                    subtitle: person.email ?? person.phone,
                    colorHex: nil,
                    replacementToken: "@\(person.fullName.split(separator: " ").first.map(String.init) ?? person.fullName)",
                    kind: .contact(person)
                )
            }
        }

        return []
    }

    func applyAutocomplete(_ option: AutocompleteOption) {
        if let range = quickAddText.range(of: #"([/@][A-Za-z0-9._'-]*)$"#, options: .regularExpression) {
            quickAddText.replaceSubrange(range, with: option.replacementToken + " ")
        }
    }

    // MARK: - Live Parsing

    func recomputeDraft() {
        let trimmed = quickAddText.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft: ParsedQuickAdd?
        if let importedScreenshotDraft, trimmed == formatQuickAddSummary(importedScreenshotDraft) {
            draft = importedScreenshotDraft
        } else {
            importedScreenshotDraft = nil
            draft = parser.parseQuickAdd(
                trimmed,
                referenceDate: Date(),
                calendar: activeCalendar,
                timeZone: settings.activeTimeZone
            )
        }
        guard var parsed = draft else {
            draftPreview = nil
            return
        }
        if let overrideKind {
            parsed.kind = overrideKind
        }
        if let customDraftTitle {
            let clean = customDraftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty { parsed.title = clean }
        }
        if let customDraftIsAllDay {
            parsed.isAllDay = customDraftIsAllDay
        }
        if let customDraftStartDate {
            parsed.startDate = customDraftStartDate
        }
        if let customDraftEndDate {
            parsed.endDate = customDraftEndDate
        }
        if let customDraftCalendarQuery {
            parsed.calendarQuery = customDraftCalendarQuery
        }
        if let customRec = customDraftRecurrence {
            parsed.recurrence = customRec
        }
        // Apply user's ⌘I / Invite pill overrides
        parsed.personQueries = parsed.personQueries.map { person in
            var copy = person
            if let override = inviteToggles[person.id] {
                copy.shouldInvite = override
            }
            return copy
        }
        draftPreview = parsed
    }

    func setDraftTitle(_ title: String) {
        customDraftTitle = title
        recomputeDraft()
    }

    func setDraftSchedule(start: Date, end: Date, isAllDay: Bool) {
        customDraftStartDate = start
        customDraftEndDate = isAllDay
            ? (activeCalendar.date(byAdding: .day, value: 1, to: activeCalendar.startOfDay(for: start)) ?? start.addingTimeInterval(86400))
            : max(start, end)
        customDraftIsAllDay = isAllDay
        recomputeDraft()
    }

    func setDraftCalendar(_ calendarTitle: String) {
        customDraftCalendarQuery = calendarTitle
        recomputeDraft()
    }

    func setDraftRecurrence(_ spec: RecurrenceSpec?) {
        customDraftRecurrence = .some(spec)
        recomputeDraft()
    }

    private func resetDraftOverrides() {
        customDraftTitle = nil
        customDraftStartDate = nil
        customDraftEndDate = nil
        customDraftIsAllDay = nil
        customDraftCalendarQuery = nil
        customDraftRecurrence = nil
    }

    func recomputePatch() {
        guard let item = selectedItem else {
            patchPreview = nil
            return
        }
        let trimmed = changeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            patchPreview = nil
            return
        }
        patchPreview = parser.parsePatch(
            trimmed,
            against: item,
            referenceDate: Date(),
            calendar: activeCalendar,
            timeZone: settings.activeTimeZone
        )
    }

    func toggleDraftKind() {
        let current = draftPreview?.kind ?? .event
        overrideKind = (current == .event) ? .reminder : .event
    }

    func togglePersonInvite(_ personId: String) {
        let current = draftPreview?.personQueries.first(where: { $0.id == personId })?.shouldInvite ?? false
        inviteToggles[personId] = !current
        recomputeDraft()
    }

    func toggleAllInvitesShortcut() {
        guard let draft = draftPreview, !draft.personQueries.isEmpty else { return }
        let anyOff = draft.personQueries.contains(where: { !$0.shouldInvite })
        for p in draft.personQueries {
            inviteToggles[p.id] = anyOff
        }
        recomputeDraft()
    }

    // MARK: - Actions

    func submitQuickAdd() async {
        guard let draft = draftPreview else { return }
        let resolvedContacts = draft.personQueries.compactMap { mention -> ContactMatch? in
            if mention.shouldInvite {
                return contacts.resolveFirst(matching: mention.query)
                    ?? ContactMatch(id: mention.query, fullName: mention.query, email: nil)
            }
            return nil
        }

        guard let created = await eventKit.addItem(
            from: draft,
            notes: quickAddNotes,
            inviteContacts: resolvedContacts,
            preserveExactTitle: customDraftTitle != nil
        ) else {
            showNotice(draft.kind == .reminder ? "Couldn’t save reminder" : "Couldn’t save event")
            return
        }
        let changedMonth = !activeCalendar.isDate(displayedMonth, equalTo: created.startDate, toGranularity: .month)
        selectedDate = created.startDate
        displayedMonth = created.startDate
        let invitedNames = draft.personQueries.filter(\.shouldInvite).map(\.query)
        if created.kind == .event && !created.attendees.isEmpty && !invitedNames.isEmpty {
            showNotice("Event added · inviting \(invitedNames.joined(separator: ", "))")
        } else if created.kind == .event && !invitedNames.isEmpty {
            showNotice("Event added to \(created.calendarTitle) · \(invitedNames.joined(separator: ", "))")
        } else {
            showNotice(created.kind == .reminder ? "Reminder added to \(created.calendarTitle)" : "Event added to \(created.calendarTitle)")
        }
        quickAddText = ""
        quickAddNotes = ""
        overrideKind = nil
        resetDraftOverrides()
        inviteToggles = [:]
        importedScreenshotDraft = nil
        draftPreview = nil
        if changedMonth {
            await eventKit.refresh(anchorMonth: created.startDate)
        }
    }

    func submitPatch() async {
        guard let item = selectedItem, let patch = patchPreview, patch.hasChanges else { return }
        if let updated = await eventKit.applyPatch(patch, to: item) {
            let changedMonth = !activeCalendar.isDate(displayedMonth, equalTo: updated.startDate, toGranularity: .month)
            selectedItem = updated
            selectedDate = updated.startDate
            displayedMonth = updated.startDate
            changeText = ""
            patchPreview = nil
            if changedMonth {
                await eventKit.refresh(anchorMonth: updated.startDate)
            }
            showNotice("Updated “\(updated.title)”")
        }
    }

    func openItem(_ item: CalendarItem) {
        selectedItem = item
        changeText = ""
        patchPreview = nil
        isSearchMode = false
    }

    func closeItemDetail() {
        selectedItem = nil
        changeText = ""
        patchPreview = nil
    }

    func requestDelete(_ item: CalendarItem) {
        if !item.attendees.isEmpty {
            confirmDeleteItem = item
        } else {
            Task {
                await eventKit.deleteItem(item)
                if selectedItem?.id == item.id {
                    closeItemDetail()
                }
            }
        }
    }

    func confirmDelete() {
        guard let item = confirmDeleteItem else { return }
        confirmDeleteItem = nil
        Task {
            await eventKit.deleteItem(item)
            if selectedItem?.id == item.id {
                closeItemDetail()
            }
        }
    }

    func joinMeeting(_ item: CalendarItem? = nil) {
        let target = item ?? eventKit.nextJoinableMeeting()
        if let url = target?.meetingLink?.url {
            NSWorkspace.shared.open(url)
        }
    }

    func handleImage(_ nsImage: NSImage) {
        guard let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        isParsingScreenshot = true
        Task {
            let parsed = await ScreenshotEventParser.parse(
                image: cgImage,
                referenceDate: Date(),
                calendar: activeCalendar
            )
            isParsingScreenshot = false
            guard var parsed else {
                showNotice("No event details found in image")
                return
            }
            quickAddText = formatQuickAddSummary(parsed)
            if let notes = parsed.notes {
                quickAddNotes = notes
                parsed.notes = nil
            }
            importedScreenshotDraft = parsed
            draftPreview = parsed
            showNotice("Screenshot read on your Mac · press Return to add")
        }
    }

    private func formatQuickAddSummary(_ parsed: ParsedQuickAdd) -> String {
        let df = DateFormatter()
        df.calendar = activeCalendar
        df.timeZone = activeCalendar.timeZone
        df.dateFormat = parsed.isAllDay ? "d MMM yyyy" : "d MMM h:mm a"
        var parts = [parsed.title, df.string(from: parsed.startDate)]
        if parsed.isAllDay {
            parts.append("all day")
        }
        if let loc = parsed.locationQuery {
            parts.append("#\(loc)")
        }
        return parts.joined(separator: " ")
    }

    func handlePasteImageIfPresent() -> Bool {
        let pb = NSPasteboard.general
        if let img = NSImage(pasteboard: pb) {
            handleImage(img)
            return true
        }
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
           let first = urls.first,
           let img = NSImage(contentsOf: first) {
            handleImage(img)
            return true
        }
        return false
    }

    // MARK: - Navigation & System Shortcuts

    func navigateDay(by delta: Int) {
        if let next = activeCalendar.date(byAdding: .day, value: delta, to: selectedDate) {
            selectedDate = next
            if !activeCalendar.isDate(next, equalTo: displayedMonth, toGranularity: .month) {
                displayedMonth = next
                Task { await eventKit.refresh(anchorMonth: next) }
            }
        }
    }

    func shiftMonth(by delta: Int) {
        if let next = activeCalendar.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = next
            Task { await eventKit.refresh(anchorMonth: next) }
        }
    }

    func goToToday() {
        let now = Date()
        selectedDate = now
        displayedMonth = now
        Task { await eventKit.refresh(anchorMonth: now) }
    }

    func jumpToDate(_ date: Date) {
        selectedDate = date
        displayedMonth = date
        showJumpToDate = false
        Task { await eventKit.refresh(anchorMonth: date) }
    }

    func openCalendarApp() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
    }

    func openRemindersApp() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Reminders.app"))
    }

    func openInMaps(address: String) {
        let encoded = address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? address
        if let url = URL(string: "maps://?q=\(encoded)") {
            NSWorkspace.shared.open(url)
        }
    }

    func wishHappyBirthday(email: String?, phone: String?, viaMessages: Bool) {
        if viaMessages, let phone {
            let cleaned = phone.replacingOccurrences(of: " ", with: "")
            if let url = URL(string: "sms:\(cleaned)&body=Happy%20Birthday!") {
                NSWorkspace.shared.open(url)
                return
            }
        }
        if let email, let url = URL(string: "mailto:\(email)?subject=Happy%20Birthday!") {
            NSWorkspace.shared.open(url)
        }
    }

    func showNotice(_ message: String) {
        noticeTask?.cancel()
        statusNotice = message
        noticeTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled {
                statusNotice = nil
            }
        }
    }
}
