import Foundation

public struct NaturalLanguageParser {
    public init() {}

    // MARK: - Public API

    public func parseQuickAdd(
        _ rawInput: String,
        referenceDate: Date = Date(),
        defaultDuration: TimeInterval = 3600,
        calendar: Calendar = .current,
        timeZone: TimeZone? = nil
    ) -> ParsedQuickAdd? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var cal = calendar
        if let tz = timeZone {
            cal.timeZone = tz
        }

        var working = trimmed
        var kind: ItemKind = .event
        var hadEventWrapper = false

        // 1. Detect reminder prefix ("todo", "task", "remind me to", "reminder:")
        if let stripped = stripReminderPrefix(from: working) {
            kind = .reminder
            working = stripped
        } else if let eventPrefixStripped = stripEventCommandPrefix(from: working) {
            hadEventWrapper = true
            working = eventPrefixStripped
        }

        // 2. Extract /calendar
        var calendarQuery: String?
        if let slashResult = extractSlashToken(from: working) {
            calendarQuery = slashResult.token
            working = slashResult.remaining
        }

        // 3. Extract @person mentions (invite = true)
        var people: [PersonMention] = []
        let atResult = extractAtMentions(from: working)
        for name in atResult.tokens {
            people.append(PersonMention(query: name, shouldInvite: true))
        }
        working = atResult.remaining

        // 4. Extract alert ("no alert", "alert 1 hour before", etc.)
        var alertOffset: TimeInterval?? = nil
        let alertResult = extractAlert(from: working)
        if let foundAlert = alertResult.alert {
            alertOffset = foundAlert
            working = alertResult.remaining
        }

        // 5. Extract recurrence ("every weekday", "every other week", "every month", "every Monday", etc.)
        var recurrence: RecurrenceSpec?
        let recResult = extractRecurrence(from: working, calendar: cal)
        if let rec = recResult.recurrence {
            recurrence = rec
            working = recResult.remaining
        }
        if hadEventWrapper,
           let eventWord = working.range(of: #"^\s*(?:new\s+)?event\b(?:\s+(?:called|named|titled))?\s*"#, options: [.regularExpression, .caseInsensitive]) {
            working.removeSubrange(eventWord)
        }

        // 6. Extract #place (also check "⌥↩: when you leave" / "when i leave")
        var locationQuery: String?
        var locationLeave = false
        let hashResult = extractPlaceTag(from: working)
        if let place = hashResult.place {
            locationQuery = place
            working = hashResult.remaining
        }
        if let leaveRange = working.range(of: #"\bwhen (?:i|you) leave\b"#, options: [.regularExpression, .caseInsensitive]) {
            locationLeave = true
            working.removeSubrange(leaveRange)
        }

        // 7. Extract "all day"
        var explicitAllDay = false
        if let allDayRange = working.range(of: #"\ball[\s-]day\b"#, options: [.regularExpression, .caseInsensitive]) {
            explicitAllDay = true
            working.removeSubrange(allDayRange)
        }

        // 8. Extract duration ("for 90 min", "for 2 hours", "for 30m")
        var explicitDuration: TimeInterval?
        let durResult = extractDuration(from: working)
        if let dur = durResult.duration {
            explicitDuration = dur
            working = durResult.remaining
        }

        // 9. Extract relative time offset ("in 5 minutes", "in five minutes", "in 2 hours", "in half an hour")
        var relativeTimeOffset: TimeInterval?
        let relTimeResult = extractRelativeTimeOffset(from: working)
        if let offset = relTimeResult.seconds {
            relativeTimeOffset = offset
            working = relTimeResult.remaining
        }

        // 10. Extract "until <time>" / "till <time>"
        var explicitEndTime: (hour: Int, minute: Int)?
        let untilResult = extractUntilTime(from: working)
        if let endT = untilResult.time {
            explicitEndTime = endT
            working = untilResult.remaining
        }

        // 10. Extract explicit time range ("9:30 - 10:30" or "1pm-2:30pm")
        var startTime: (hour: Int, minute: Int)?
        let rangeResult = extractTimeRange(from: working)
        if let range = rangeResult.range {
            startTime = range.start
            explicitEndTime = range.end
            working = rangeResult.remaining
        } else {
            // Single time ("at 3pm", "1pm", "9:30", "7:40am", "noon")
            let timeResult = extractSingleTime(from: working)
            if let t = timeResult.time {
                startTime = t
                working = timeResult.remaining
            }
        }

        // 11. Extract date ("today", "tomorrow", "in 2 weeks", "Friday", "on the 1st", "18th", "Nov 7", "2026-12-10")
        var parsedDate: Date?
        var hadExplicitDate = false
        let dateResult = extractDate(from: working, referenceDate: referenceDate, calendar: cal)
        if let d = dateResult.date {
            parsedDate = d
            hadExplicitDate = true
            working = dateResult.remaining
        }

        // Clean trailing connectors ("at", "on", "in", "by") left behind after extraction
        if (hadEventWrapper || (kind == .reminder && relativeTimeOffset != nil)),
           let leadTo = working.range(of: #"^\s*(?:to|for)\s+"#, options: [.regularExpression, .caseInsensitive]) {
            working.removeSubrange(leadTo)
        }
        var title = cleanTitle(working)
        if (kind == .reminder || hadEventWrapper) && !title.isEmpty {
            title = title.prefix(1).uppercased() + title.dropFirst()
        }
        if title.isEmpty {
            title = kind == .reminder ? "New Reminder" : "New Event"
        }

        // 12. Detect "with <Name>" in title (links contact without deleting from title)
        let withMatches = extractWithPeople(from: title)
        for w in withMatches {
            if !people.contains(where: { $0.query.caseInsensitiveCompare(w) == .orderedSame }) {
                people.append(PersonMention(query: w, shouldInvite: false))
            }
        }

        // 13. Resolve final start & end dates
        let baseDay = parsedDate ?? cal.startOfDay(for: referenceDate)

        // Check meal inference if no explicit time or relative offset was specified
        if startTime == nil && relativeTimeOffset == nil && !explicitAllDay {
            if let mealTime = inferMealTime(from: title) {
                startTime = mealTime
            }
        }

        let isAllDay = explicitAllDay
        var finalStart: Date
        var finalEnd: Date

        if isAllDay {
            finalStart = cal.startOfDay(for: baseDay)
            finalEnd = cal.date(byAdding: .day, value: 1, to: finalStart) ?? finalStart.addingTimeInterval(86400)
        } else if let relSec = relativeTimeOffset, startTime == nil {
            let minuteBase = cal.date(bySetting: .second, value: 0, of: referenceDate) ?? referenceDate
            finalStart = minuteBase.addingTimeInterval(relSec)
            let dur = explicitDuration ?? (kind == .reminder ? 0 : defaultDuration)
            finalEnd = finalStart.addingTimeInterval(dur)
        } else if let st = startTime {
            var comps = cal.dateComponents([.year, .month, .day], from: baseDay)
            comps.hour = st.hour
            comps.minute = st.minute
            comps.second = 0
            var candidate = cal.date(from: comps) ?? baseDay
            // If no explicit date was given and the time already passed today, bump to tomorrow
            if !hadExplicitDate && candidate < referenceDate.addingTimeInterval(-300) {
                candidate = cal.date(byAdding: .day, value: 1, to: candidate) ?? candidate
            }
            finalStart = candidate
            if let et = explicitEndTime {
                var endComps = cal.dateComponents([.year, .month, .day], from: finalStart)
                endComps.hour = et.hour
                endComps.minute = et.minute
                endComps.second = 0
                var endCandidate = cal.date(from: endComps) ?? finalStart.addingTimeInterval(defaultDuration)
                if endCandidate <= finalStart {
                    endCandidate = cal.date(byAdding: .day, value: 1, to: endCandidate) ?? endCandidate
                }
                finalEnd = endCandidate
            } else {
                let dur = explicitDuration ?? (kind == .reminder ? 0 : defaultDuration)
                finalEnd = finalStart.addingTimeInterval(dur)
            }
        } else {
            // No explicit time & no meal keyword
            if kind == .reminder {
                var comps = cal.dateComponents([.year, .month, .day], from: baseDay)
                comps.hour = 9
                comps.minute = 0
                comps.second = 0
                finalStart = cal.date(from: comps) ?? baseDay
                finalEnd = finalStart
            } else if hadExplicitDate {
                // Event on a future/specific day with no time -> 9:00 AM for 1 hour (or next hour if today)
                var comps = cal.dateComponents([.year, .month, .day], from: baseDay)
                if cal.isDate(baseDay, inSameDayAs: referenceDate) {
                    let curHour = cal.component(.hour, from: referenceDate)
                    comps.hour = min(23, curHour + 1)
                } else {
                    comps.hour = 9
                }
                comps.minute = 0
                comps.second = 0
                finalStart = cal.date(from: comps) ?? baseDay
                finalEnd = finalStart.addingTimeInterval(explicitDuration ?? defaultDuration)
            } else {
                // Only title typed, e.g. "Dentist" -> next hour today
                let nextHour = cal.date(bySetting: .minute, value: 0, of: referenceDate.addingTimeInterval(3600)) ?? referenceDate
                finalStart = nextHour
                finalEnd = finalStart.addingTimeInterval(explicitDuration ?? defaultDuration)
            }
        }

        return ParsedQuickAdd(
            kind: kind,
            title: title,
            startDate: finalStart,
            endDate: finalEnd,
            isAllDay: isAllDay,
            calendarQuery: calendarQuery,
            personQueries: people,
            locationQuery: locationQuery,
            alertSecondsBefore: alertOffset,
            recurrence: recurrence,
            timeZoneIdentifier: timeZone?.identifier,
            locationTriggerOnLeave: locationLeave
        )
    }

    // MARK: - Incremental Patch Parsing ("Type what's different")

    public func parsePatch(
        _ rawInput: String,
        against item: CalendarItem,
        referenceDate: Date = Date(),
        calendar: Calendar = .current,
        timeZone: TimeZone? = nil
    ) -> ParsedPatch {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ParsedPatch() }

        var cal = calendar
        if let tz = timeZone {
            cal.timeZone = tz
        } else if let itemTZ = item.timeZoneIdentifier, let tz = TimeZone(identifier: itemTZ) {
            cal.timeZone = tz
        }

        var working = trimmed
        var patch = ParsedPatch()

        // 1. Calendar / move to <Cal> or /<Cal> (before stripping edit prefixes like "move to")
        if let slash = extractSlashToken(from: working) {
            patch.newCalendarQuery = slash.token
            working = slash.remaining
        } else if let moveMatch = extractMoveToCalendar(from: working) {
            patch.newCalendarQuery = moveMatch.calendarName
            working = moveMatch.remaining
        }

        // Strip common conversational prefixes in edit mode ("push it to", "move it to", "change to", "make it", "reschedule to")
        working = stripEditPrefixes(from: working)

        // 2. Alert
        let alertRes = extractAlert(from: working)
        if let found = alertRes.alert {
            patch.newAlertSecondsBefore = found
            working = alertRes.remaining
        }

        // 3. Recurrence ("no repeat" or "every ...")
        if let noRep = working.range(of: #"\b(?:no repeat|never repeat|stop repeating|once)\b"#, options: [.regularExpression, .caseInsensitive]) {
            patch.newRecurrence = .some(nil)
            working.removeSubrange(noRep)
        } else {
            let recRes = extractRecurrence(from: working, calendar: cal)
            if let rec = recRes.recurrence {
                patch.newRecurrence = .some(rec)
                working = recRes.remaining
            }
        }

        // 4. Place (#place)
        let placeRes = extractPlaceTag(from: working)
        if let place = placeRes.place {
            patch.newLocation = place
            working = placeRes.remaining
        }

        // 5. All day
        if let allDayRange = working.range(of: #"\ball[\s-]day\b"#, options: [.regularExpression, .caseInsensitive]) {
            patch.newIsAllDay = true
            working.removeSubrange(allDayRange)
        }

        // 6. Duration ("for 2 hours")
        let durRes = extractDuration(from: working)
        let explicitDuration = durRes.duration
        working = durRes.remaining

        // 7. Relative offset ("in 10 minutes", "in five minutes", "in an hour")
        var patchRelativeOffset: TimeInterval?
        let relOffsetRes = extractRelativeTimeOffset(from: working)
        if let offset = relOffsetRes.seconds {
            patchRelativeOffset = offset
            working = relOffsetRes.remaining
        }

        // 8. Until ("until 11am")
        let untilRes = extractUntilTime(from: working)
        let explicitEndTime = untilRes.time
        working = untilRes.remaining

        // 8. Time range or single time
        var explicitStartTime: (hour: Int, minute: Int)?
        var rangeEndTime: (hour: Int, minute: Int)?
        let rangeRes = extractTimeRange(from: working)
        if let r = rangeRes.range {
            explicitStartTime = r.start
            rangeEndTime = r.end
            working = rangeRes.remaining
        } else {
            let tRes = extractSingleTime(from: working)
            if let t = tRes.time {
                explicitStartTime = t
                working = tRes.remaining
            }
        }

        // 9. Date ("Friday", "tomorrow", "18th", etc.)
        // In edit mode, "push it to Friday" when item is on Friday should push to next Friday.
        let dateRes = extractDate(from: working, referenceDate: item.startDate, calendar: cal, preferFutureFromToday: referenceDate)
        let explicitDate = dateRes.date
        working = dateRes.remaining

        // 10. Compute resulting startDate & endDate preserving untouched components
        let existingDuration = max(item.kind == .reminder ? 0 : 1800, item.duration)
        var computedStart = item.startDate
        var computedEnd = item.endDate
        var dateOrTimeChanged = false

        if patch.newIsAllDay == true {
            let dayBase = explicitDate ?? item.startDate
            computedStart = cal.startOfDay(for: dayBase)
            computedEnd = cal.date(byAdding: .day, value: 1, to: computedStart) ?? computedStart.addingTimeInterval(86400)
            dateOrTimeChanged = true
        } else {
            if let relSec = patchRelativeOffset, explicitStartTime == nil {
                let minuteBase = cal.date(bySetting: .second, value: 0, of: referenceDate) ?? referenceDate
                computedStart = minuteBase.addingTimeInterval(relSec)
                computedEnd = computedStart.addingTimeInterval(explicitDuration ?? (item.kind == .reminder ? 0 : existingDuration))
                dateOrTimeChanged = true
                if item.isAllDay && patch.newIsAllDay == nil {
                    patch.newIsAllDay = false
                }
            }

            if let newDay = explicitDate {
                let dayComps = cal.dateComponents([.year, .month, .day], from: newDay)
                var startComps = cal.dateComponents([.hour, .minute, .second], from: computedStart)
                startComps.year = dayComps.year
                startComps.month = dayComps.month
                startComps.day = dayComps.day
                if let merged = cal.date(from: startComps) {
                    computedStart = merged
                    computedEnd = merged.addingTimeInterval(existingDuration)
                    dateOrTimeChanged = true
                }
            }

            if let newTime = explicitStartTime {
                var startComps = cal.dateComponents([.year, .month, .day], from: computedStart)
                startComps.hour = newTime.hour
                startComps.minute = newTime.minute
                startComps.second = 0
                if let merged = cal.date(from: startComps) {
                    computedStart = merged
                    computedEnd = merged.addingTimeInterval(explicitDuration ?? existingDuration)
                    dateOrTimeChanged = true
                    if item.isAllDay && patch.newIsAllDay == nil {
                        patch.newIsAllDay = false
                    }
                }
            }

            if let dur = explicitDuration {
                computedEnd = computedStart.addingTimeInterval(dur)
                dateOrTimeChanged = true
            }

            if let endT = rangeEndTime ?? explicitEndTime {
                var endComps = cal.dateComponents([.year, .month, .day], from: computedStart)
                endComps.hour = endT.hour
                endComps.minute = endT.minute
                endComps.second = 0
                if var mergedEnd = cal.date(from: endComps) {
                    if mergedEnd <= computedStart {
                        mergedEnd = cal.date(byAdding: .day, value: 1, to: mergedEnd) ?? mergedEnd
                    }
                    computedEnd = mergedEnd
                    dateOrTimeChanged = true
                }
            }
        }

        if dateOrTimeChanged {
            if computedStart != item.startDate {
                patch.newStartDate = computedStart
            }
            if computedEnd != item.endDate {
                patch.newEndDate = computedEnd
            }
        }

        // 11. Leftover text = new title (if any meaningful text remains)
        let cleanedTitle = cleanTitle(working)
        if !cleanedTitle.isEmpty && cleanedTitle != item.title {
            patch.newTitle = cleanedTitle
        }

        // 12. Build PatchDiffLines for preview card
        var diffs: [PatchDiffLine] = []
        let df = DateFormatter()
        df.calendar = cal
        df.timeZone = cal.timeZone
        df.dateFormat = "EEE d MMM, h:mm a"

        let allDayDF = DateFormatter()
        allDayDF.calendar = cal
        allDayDF.timeZone = cal.timeZone
        allDayDF.dateFormat = "EEE d MMM"

        if let newT = patch.newTitle {
            diffs.append(PatchDiffLine(label: "title", before: item.title, after: newT))
        }
        if let newCal = patch.newCalendarQuery {
            diffs.append(PatchDiffLine(label: "calendar", before: item.calendarTitle, after: newCal))
        }
        if let newAllDay = patch.newIsAllDay, newAllDay != item.isAllDay {
            diffs.append(PatchDiffLine(label: "all day", before: item.isAllDay ? "Yes" : "No", after: newAllDay ? "Yes" : "No"))
        }
        if let newStart = patch.newStartDate {
            let fmt = (patch.newIsAllDay ?? item.isAllDay) ? allDayDF : df
            diffs.append(PatchDiffLine(label: "starts", before: fmt.string(from: item.startDate), after: fmt.string(from: newStart)))
        }
        if let newEnd = patch.newEndDate, item.kind == .event {
            let fmt = (patch.newIsAllDay ?? item.isAllDay) ? allDayDF : df
            diffs.append(PatchDiffLine(label: "ends", before: fmt.string(from: item.endDate), after: fmt.string(from: newEnd)))
        }
        if let newLoc = patch.newLocation {
            diffs.append(PatchDiffLine(label: "where", before: item.location ?? "None", after: newLoc))
        }
        if let recOpt = patch.newRecurrence {
            let afterStr = recOpt?.description ?? "Never"
            diffs.append(PatchDiffLine(label: "repeat", before: item.recurrenceDescription ?? "Never", after: afterStr))
        }
        if let alertOpt = patch.newAlertSecondsBefore {
            let afterStr: String
            if let sec = alertOpt {
                afterStr = formatAlertOffset(sec)
            } else {
                afterStr = "None"
            }
            let beforeStr = item.alertOffsets.first.map { formatAlertOffset($0) } ?? "Default"
            diffs.append(PatchDiffLine(label: "alert", before: beforeStr, after: afterStr))
        }
        patch.diffLines = diffs
        return patch
    }

    // MARK: - Helpers

    private func formatAlertOffset(_ seconds: TimeInterval) -> String {
        let mins = Int(round(abs(seconds) / 60))
        if mins == 0 { return "At time of event" }
        if mins < 60 { return "\(mins)m before" }
        let hours = mins / 60
        if hours < 24 { return "\(hours)h before" }
        let days = hours / 24
        return "\(days)d before"
    }

    private func stripReminderPrefix(from text: String) -> String? {
        let patterns = [
            #"^(?:remind\s+me\s+to|remind\s+me)\s+"#,
            #"^(?:todo|to-do|task)\s*[:\-]?\s+"#,
            #"^reminder\s*[:\-]\s*"#
        ]
        for pat in patterns {
            if let range = text.range(of: pat, options: [.regularExpression, .caseInsensitive]) {
                var rest = String(text[range.upperBound...])
                rest = rest.trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty {
                    return rest.prefix(1).uppercased() + rest.dropFirst()
                }
                return rest
            }
        }
        return nil
    }

    private func stripEventCommandPrefix(from text: String) -> String? {
        let pat = #"^(?:add|create|schedule|make|book)\s+(?:(?:an?|the|new)\s+)?(?=(?:(?:daily|weekly|monthly|yearly|everyday|every\s+\w+)\s+)?event\b)"#
        guard let range = text.range(of: pat, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        return String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
    }

    private func stripEditPrefixes(from text: String) -> String {
        var result = text
        let patterns = [
            #"^(?:push|move|reschedule|shift|bump)\s+(?:it|this|event|reminder)?\s*(?:to|for|until|till)?\s+"#,
            #"^(?:change|set|update|make)\s+(?:it|this)?\s*(?:to)?\s+"#,
            #"^(?:rename|retitle)\s+(?:it|this)?\s*(?:to)?\s+"#
        ]
        for pat in patterns {
            if let range = result.range(of: pat, options: [.regularExpression, .caseInsensitive]) {
                result = String(result[range.upperBound...])
                break
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    private func extractSlashToken(from text: String) -> (token: String, remaining: String)? {
        guard let regex = try? NSRegularExpression(pattern: #"(?:^|\s)/([A-Za-z0-9][A-Za-z0-9_-]*)"#, options: []) else {
            return nil
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: nsRange),
              let fullRange = Range(match.range, in: text),
              let capRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        let token = String(text[capRange])
        var remaining = text
        remaining.replaceSubrange(fullRange, with: " ")
        return (token, remaining)
    }

    private func extractMoveToCalendar(from text: String) -> (calendarName: String, remaining: String)? {
        guard let regex = try? NSRegularExpression(pattern: #"\b(?:move\s+to|calendar\s*:?)\s+([A-Za-z0-9][A-Za-z0-9 _-]{0,24})$"#, options: [.caseInsensitive]) else {
            return nil
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: nsRange),
              let fullRange = Range(match.range, in: text),
              let capRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        let calName = String(text[capRange]).trimmingCharacters(in: .whitespaces)
        var remaining = text
        remaining.replaceSubrange(fullRange, with: "")
        return (calName, remaining)
    }

    private func extractAtMentions(from text: String) -> (tokens: [String], remaining: String) {
        guard let regex = try? NSRegularExpression(pattern: #"(?:^|\s)@([A-Za-z][A-Za-z0-9._'-]*)"#, options: []) else {
            return ([], text)
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, options: [], range: nsRange)
        var tokens: [String] = []
        var remaining = text
        for match in matches.reversed() {
            if let capRange = Range(match.range(at: 1), in: text),
               let fullRange = Range(match.range, in: text) {
                tokens.insert(String(text[capRange]), at: 0)
                remaining.replaceSubrange(fullRange, with: " ")
            }
        }
        return (tokens, remaining)
    }

    private func extractWithPeople(from title: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"\bwith\s+([A-Z][a-zA-Z'-]+(?:\s+[A-Z][a-zA-Z'-]+)?)"#, options: []) else {
            return []
        }
        let nsRange = NSRange(title.startIndex..<title.endIndex, in: title)
        return regex.matches(in: title, options: [], range: nsRange).compactMap { m in
            guard let r = Range(m.range(at: 1), in: title) else { return nil }
            return String(title[r])
        }
    }

    private func extractPlaceTag(from text: String) -> (place: String?, remaining: String) {
        // Captures `#blue bottle` up to another tag `/`, `@`, or end
        guard let regex = try? NSRegularExpression(pattern: #"(?:^|\s)#([^/@#]+?)(?=\s+(?:\/|@|today|tomorrow|yesterday|at\s+\d|every\s+|alert\s+|no\s+alert|for\s+\d|when\s+)|$)"#, options: [.caseInsensitive]) else {
            return (nil, text)
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: nsRange),
              let fullRange = Range(match.range, in: text),
              let capRange = Range(match.range(at: 1), in: text) else {
            return (nil, text)
        }
        let place = String(text[capRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        var remaining = text
        remaining.replaceSubrange(fullRange, with: " ")
        return (place.isEmpty ? nil : place, remaining)
    }

    private func extractAlert(from text: String) -> (alert: TimeInterval??, remaining: String) {
        if let range = text.range(of: #"\bno\s+alert\b"#, options: [.regularExpression, .caseInsensitive]) {
            var remaining = text
            remaining.replaceSubrange(range, with: " ")
            return (.some(nil), remaining)
        }
        let pat = #"\balert\s+(\d+(?:\.\d+)?)\s*(min(?:ute)?s?|m|hour?s?|hrs?|h|days?|d|weeks?|w)\s*(?:before)?\b"#
        guard let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) else {
            return (nil, text)
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: nsRange),
              let fullRange = Range(match.range, in: text),
              let numRange = Range(match.range(at: 1), in: text),
              let unitRange = Range(match.range(at: 2), in: text),
              let val = Double(text[numRange]) else {
            return (nil, text)
        }
        let unit = text[unitRange].lowercased()
        let mult: Double
        if unit.hasPrefix("w") { mult = 604800 }
        else if unit.hasPrefix("d") { mult = 86400 }
        else if unit.hasPrefix("h") { mult = 3600 }
        else { mult = 60 }

        var remaining = text
        remaining.replaceSubrange(fullRange, with: " ")
        return (.some(val * mult), remaining)
    }

    private func extractRecurrence(from text: String, calendar: Calendar) -> (recurrence: RecurrenceSpec?, remaining: String) {
        let specs: [(pattern: String, make: () -> RecurrenceSpec)] = [
            (#"\bevery\s+weekday(?:s)?\b"#, {
                RecurrenceSpec(frequency: .weekly, interval: 1, daysOfWeek: [2, 3, 4, 5, 6], description: "Every weekday")
            }),
            (#"\bevery\s+weekend(?:s)?\b"#, {
                RecurrenceSpec(frequency: .weekly, interval: 1, daysOfWeek: [1, 7], description: "Every weekend")
            }),
            (#"\b(?:every\s+other\s+week|biweekly|every\s+2\s+weeks)\b"#, {
                RecurrenceSpec(frequency: .weekly, interval: 2, description: "Every 2 weeks")
            }),
            (#"\b(?:every\s*day|daily|each\s+day)\b"#, {
                RecurrenceSpec(frequency: .daily, interval: 1, description: "Every day")
            }),
            (#"\b(?:every\s+week|weekly)\b"#, {
                RecurrenceSpec(frequency: .weekly, interval: 1, description: "Every week")
            }),
            (#"\b(?:every\s+month|monthly)\b"#, {
                RecurrenceSpec(frequency: .monthly, interval: 1, description: "Every month")
            }),
            (#"\b(?:every\s+year|yearly|annually)\b"#, {
                RecurrenceSpec(frequency: .yearly, interval: 1, description: "Every year")
            })
        ]

        for (pat, make) in specs {
            if let range = text.range(of: pat, options: [.regularExpression, .caseInsensitive]) {
                var remaining = text
                remaining.replaceSubrange(range, with: " ")
                return (make(), remaining)
            }
        }

        // "every Monday", "every Tue", etc.
        let weekdayPattern = #"\bevery\s+(sunday|sun|monday|mon|tuesday|tues|tue|wednesday|wed|thursday|thur|thu|friday|fri|saturday|sat)\b"#
        if let regex = try? NSRegularExpression(pattern: weekdayPattern, options: [.caseInsensitive]) {
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, options: [], range: nsRange),
               let fullRange = Range(match.range, in: text),
               let dayRange = Range(match.range(at: 1), in: text) {
                let dayToken = String(text[dayRange]).lowercased()
                if let wd = weekdayNumber(for: dayToken) {
                    let name = calendar.weekdaySymbols[wd - 1]
                    var remaining = text
                    remaining.replaceSubrange(fullRange, with: " ")
                    return (RecurrenceSpec(frequency: .weekly, interval: 1, daysOfWeek: [wd], description: "Every \(name)"), remaining)
                }
            }
        }

        return (nil, text)
    }

    private func extractDuration(from text: String) -> (duration: TimeInterval?, remaining: String) {
        let pat = #"\bfor\s+(\d+(?:\.\d+)?)\s*(min(?:ute)?s?|m|hour?s?|hrs?|h)\b"#
        guard let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) else {
            return (nil, text)
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: nsRange),
              let fullRange = Range(match.range, in: text),
              let numRange = Range(match.range(at: 1), in: text),
              let unitRange = Range(match.range(at: 2), in: text),
              let val = Double(text[numRange]) else {
            return (nil, text)
        }
        let unit = text[unitRange].lowercased()
        let seconds = unit.hasPrefix("h") ? val * 3600 : val * 60
        var remaining = text
        remaining.replaceSubrange(fullRange, with: " ")
        return (seconds, remaining)
    }

    private func extractRelativeTimeOffset(from text: String) -> (seconds: TimeInterval?, remaining: String) {
        let wordNums = #"half\s+(?:a|an)|(?:twenty|thirty|forty|fifty)(?:[\s-]+(?:one|two|three|four|five|six|seven|eight|nine))?|a|an|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|sixty"#
        let numericPat = #"\bin\s+(\d+(?:\.\d+)?)\s*(minutes?|mins?|min|m|hours?|hrs?|hr|h)\b"#
        let spokenPat = "\\bin\\s+(\(wordNums))\\s+(minutes?|mins?|min|hours?|hrs?|hr)\\b"

        for pat in [numericPat, spokenPat] {
            guard let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) else { continue }
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, options: [], range: nsRange),
               let fullRange = Range(match.range, in: text),
               let numRange = Range(match.range(at: 1), in: text),
               let unitRange = Range(match.range(at: 2), in: text),
               let qty = parseSpokenNumber(String(text[numRange])) {
                let unit = text[unitRange].lowercased()
                let multiplier: TimeInterval = unit.hasPrefix("h") ? 3600 : 60
                var remaining = text
                remaining.replaceSubrange(fullRange, with: " ")
                return (round(qty * multiplier), remaining)
            }
        }
        return (nil, text)
    }

    private func parseSpokenNumber(_ raw: String) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let val = Double(s) { return val }
        if s.hasPrefix("half") { return 0.5 }
        let single: [String: Double] = [
            "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
            "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11,
            "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16,
            "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30,
            "forty": 40, "fifty": 50, "sixty": 60
        ]
        if let direct = single[s] { return direct }
        let parts = s.replacingOccurrences(of: "-", with: " ").split(separator: " ").map(String.init)
        if parts.count == 2, let tens = single[parts[0]], let ones = single[parts[1]] {
            return tens + ones
        }
        return nil
    }

    private func extractUntilTime(from text: String) -> (time: (hour: Int, minute: Int)?, remaining: String) {
        let pat = #"\b(?:until|till)\s+(\d{1,2}(?:[:.]\d{2})?\s*(?:am|pm)?)\b"#
        guard let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) else {
            return (nil, text)
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: nsRange),
              let fullRange = Range(match.range, in: text),
              let timeRange = Range(match.range(at: 1), in: text),
              let parsed = parseTimeString(String(text[timeRange])) else {
            return (nil, text)
        }
        var remaining = text
        remaining.replaceSubrange(fullRange, with: " ")
        return (parsed, remaining)
    }

    private func extractTimeRange(from text: String) -> (range: (start: (Int, Int), end: (Int, Int))?, remaining: String) {
        let patterns = [
            #"\b(?:(?:starting|beginning)\s+)?between\s+(\d{1,2}(?:[:.]\d{2})?\s*(?:am|pm)?)\s*(?:-|–|—|to|and)\s*(\d{1,2}(?:[:.]\d{2})?\s*(?:am|pm)?)\b"#,
            #"\b(?:(?:(?:starting|beginning)\s+)?(?:from\s+)?)(\d{1,2}(?:[:.]\d{2})?\s*(?:am|pm)?)\s*(?:-|–|—|to)\s*(\d{1,2}(?:[:.]\d{2})?\s*(?:am|pm)?)\b"#
        ]
        for (idx, pat) in patterns.enumerated() {
            guard let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) else { continue }
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            let matches = regex.matches(in: text, options: [], range: nsRange)
            for match in matches {
                guard let fullRange = Range(match.range, in: text),
                      let r1 = Range(match.range(at: 1), in: text),
                      let r2 = Range(match.range(at: 2), in: text) else { continue }

                // Skip slices immediately preceded by '-' or '.' or '/' (e.g., 2026-12-10)
                if fullRange.lowerBound > text.startIndex {
                    let prev = text[text.index(before: fullRange.lowerBound)]
                    if prev == "-" || prev == "." || prev == "/" { continue }
                }

                let full = String(text[fullRange]).lowercased()
                let s1 = String(text[r1])
                let s2 = String(text[r2])
                let s1L = s1.lowercased()
                let s2L = s2.lowercased()

                // Without `between`/`from`, require at least one explicit time marker (`:`, `.`, `am`, `pm`)
                if idx == 1 && !(full.hasPrefix("from ") || full.hasPrefix("starting ") || full.hasPrefix("beginning ")) {
                    let hasMarker = s1L.contains(":") || s1L.contains(".") || s1L.contains("am") || s1L.contains("pm")
                        || s2L.contains(":") || s2L.contains(".") || s2L.contains("am") || s2L.contains("pm")
                    if !hasMarker { continue }
                }

                guard var t1 = parseTimeString(s1, applyWorkdayHeuristic: false),
                      var t2 = parseTimeString(s2, applyWorkdayHeuristic: false) else { continue }

                if s2L.contains("pm") && !s1L.contains("am") && !s1L.contains("pm") {
                    if t1.hour < 12 && t1.hour <= (t2.hour - 12) {
                        t1.hour += 12
                    }
                }
                if t2.hour < t1.hour && !s2L.contains("am") && t2.hour < 12 {
                    t2.hour += 12
                }

                var remaining = text
                remaining.replaceSubrange(fullRange, with: " ")
                return ((t1, t2), remaining)
            }
        }
        return (nil, text)
    }

    private func extractSingleTime(from text: String) -> (time: (hour: Int, minute: Int)?, remaining: String) {
        // Explicit "at 4", "starting at 5 am", "at 9:30", "at 7.30", "1pm", "7:40am", "14:30"
        let patterns = [
            #"\b(?:(?:starting|beginning)\s+)?(?:at\s+)?(\d{1,2}[:.]\d{2}\s*(?:am|pm)?)\b"#,
            #"\b(?:(?:starting|beginning)\s+)?(?:at\s+)?(\d{1,2}\s*(?:am|pm))\b"#,
            #"\b(?:(?:starting|beginning)\s+)?at\s+(\d{1,2})\b"#,
            #"\b(noon|midnight)\b"#
        ]
        for pat in patterns {
            guard let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) else { continue }
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, options: [], range: nsRange),
               let fullRange = Range(match.range, in: text),
               let capRange = Range(match.range(at: 1), in: text) {
                if fullRange.lowerBound > text.startIndex {
                    let prev = text[text.index(before: fullRange.lowerBound)]
                    if prev == "-" || prev == "." || prev == "/" { continue }
                }
                let raw = String(text[capRange])
                if let parsed = parseTimeString(raw) {
                    var remaining = text
                    remaining.replaceSubrange(fullRange, with: " ")
                    return (parsed, remaining)
                }
            }
        }
        return (nil, text)
    }

    private func parseTimeString(_ raw: String, applyWorkdayHeuristic: Bool = true) -> (hour: Int, minute: Int)? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s == "noon" { return (12, 0) }
        if s == "midnight" { return (0, 0) }

        let isPM = s.hasSuffix("pm")
        let isAM = s.hasSuffix("am")
        let core = s.replacingOccurrences(of: "am", with: "")
            .replacingOccurrences(of: "pm", with: "")
            .trimmingCharacters(in: .whitespaces)

        let parts = core.split { $0 == ":" || $0 == "." }
        guard !parts.isEmpty && parts.count <= 2 else { return nil }
        guard let hourRaw = Int(parts[0]) else { return nil }
        let minute: Int
        if parts.count == 2 {
            guard parts[1].count == 2, let m = Int(parts[1]) else { return nil }
            minute = m
        } else {
            minute = 0
        }
        guard hourRaw >= 0 && hourRaw <= 23 && minute >= 0 && minute <= 59 else { return nil }

        var hour = hourRaw
        if isPM {
            if hour < 12 { hour += 12 }
        } else if isAM {
            if hour == 12 { hour = 0 }
        } else if applyWorkdayHeuristic && hour >= 1 && hour <= 7 && parts.count == 1 {
            // Heuristic: "at 4" -> 4:00 PM during workday unless specified
            hour += 12
        }
        return (hour, minute)
    }

    private func extractDate(
        from text: String,
        referenceDate: Date,
        calendar: Calendar,
        preferFutureFromToday: Date? = nil
    ) -> (date: Date?, remaining: String) {
        let baseAnchor = preferFutureFromToday ?? referenceDate

        // 1. Relative keywords: today, tomorrow, yesterday
        let relPatterns: [(String, Int)] = [
            (#"\b(?:today|tod)\b"#, 0),
            (#"\b(?:tomorrow|tmrw|tmr)\b"#, 1),
            (#"\byesterday\b"#, -1)
        ]
        for (pat, offset) in relPatterns {
            if let range = text.range(of: pat, options: [.regularExpression, .caseInsensitive]) {
                var remaining = text
                remaining.replaceSubrange(range, with: " ")
                let d = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: baseAnchor))
                return (d, remaining)
            }
        }

        // 2. "in N days/weeks/months" (digits or words like "in two days", "in a week")
        let wordCount = #"a|an|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|fourteen|fifteen|thirty|\d+"#
        if let regex = try? NSRegularExpression(pattern: "\\bin\\s+(\(wordCount))\\s+(day|days|week|weeks|month|months)\\b", options: [.caseInsensitive]) {
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, options: [], range: nsRange),
               let fullRange = Range(match.range, in: text),
               let nRange = Range(match.range(at: 1), in: text),
               let uRange = Range(match.range(at: 2), in: text),
               let parsedN = parseSpokenNumber(String(text[nRange])) {
                let n = Int(parsedN)
                let u = text[uRange].lowercased()
                let comp: Calendar.Component = u.hasPrefix("w") ? .weekOfYear : (u.hasPrefix("m") ? .month : .day)
                let d = calendar.date(byAdding: comp, value: n, to: calendar.startOfDay(for: baseAnchor))
                var remaining = text
                remaining.replaceSubrange(fullRange, with: " ")
                return (d, remaining)
            }
        }

        // 3. Weekday ("next Friday", "this Friday", "on Friday", "Friday", "sat")
        let wdPat = #"\b(?:(next|this)\s+)?(?:on\s+)?(sunday|sun|monday|mon|tuesday|tues|tue|wednesday|wed|thursday|thur|thu|friday|fri|saturday|sat)\b"#
        if let regex = try? NSRegularExpression(pattern: wdPat, options: [.caseInsensitive]) {
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, options: [], range: nsRange),
               let fullRange = Range(match.range, in: text),
               let dayRange = Range(match.range(at: 2), in: text) {
                let qualifier = Range(match.range(at: 1), in: text).map { String(text[$0]).lowercased() }
                if let targetWD = weekdayNumber(for: String(text[dayRange]).lowercased()) {
                    let resolved = resolveWeekday(
                        targetWD,
                        qualifier: qualifier,
                        referenceDate: referenceDate,
                        calendar: calendar
                    )
                    var remaining = text
                    remaining.replaceSubrange(fullRange, with: " ")
                    return (resolved, remaining)
                }
            }
        }

        // 4. Month + Day or Day + Month ("Nov 7", "7 November", "December 25 2026")
        let months = monthMap()
        let monthNames = months.keys.joined(separator: "|")
        let mdyPat = "\\b(\(monthNames))\\s+(\\d{1,2})(?:st|nd|rd|th)?(?:,?\\s+(\\d{4}))?\\b"
        if let regex = try? NSRegularExpression(pattern: mdyPat, options: [.caseInsensitive]) {
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, options: [], range: nsRange),
               let fullRange = Range(match.range, in: text),
               let mRange = Range(match.range(at: 1), in: text),
               let dRange = Range(match.range(at: 2), in: text),
               let month = months[String(text[mRange]).lowercased()],
               let day = Int(text[dRange]) {
                let year = Range(match.range(at: 3), in: text).flatMap { Int(text[$0]) }
                if let d = resolveMonthDay(month: month, day: day, year: year, referenceDate: baseAnchor, calendar: calendar) {
                    var remaining = text
                    remaining.replaceSubrange(fullRange, with: " ")
                    return (d, remaining)
                }
            }
        }

        let dmyPat = "\\b(\\d{1,2})(?:st|nd|rd|th)?\\s+(?:of\\s+)?(\(monthNames))(?:,?\\s+(\\d{4}))?\\b"
        if let regex = try? NSRegularExpression(pattern: dmyPat, options: [.caseInsensitive]) {
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, options: [], range: nsRange),
               let fullRange = Range(match.range, in: text),
               let dRange = Range(match.range(at: 1), in: text),
               let mRange = Range(match.range(at: 2), in: text),
               let month = months[String(text[mRange]).lowercased()],
               let day = Int(text[dRange]) {
                let year = Range(match.range(at: 3), in: text).flatMap { Int(text[$0]) }
                if let d = resolveMonthDay(month: month, day: day, year: year, referenceDate: baseAnchor, calendar: calendar) {
                    var remaining = text
                    remaining.replaceSubrange(fullRange, with: " ")
                    return (d, remaining)
                }
            }
        }

        // 5. Ordinal day of month ("on the 1st", "18th")
        if let regex = try? NSRegularExpression(pattern: #"\b(?:on\s+(?:the\s+)?)?(\d{1,2})(?:st|nd|rd|th)\b"#, options: [.caseInsensitive]) {
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, options: [], range: nsRange),
               let fullRange = Range(match.range, in: text),
               let dRange = Range(match.range(at: 1), in: text),
               let day = Int(text[dRange]), (1...31).contains(day) {
                if let d = resolveOrdinalDay(day, referenceDate: baseAnchor, calendar: calendar) {
                    var remaining = text
                    remaining.replaceSubrange(fullRange, with: " ")
                    return (d, remaining)
                }
            }
        }

        // 6. ISO date ("2026-12-10")
        if let regex = try? NSRegularExpression(pattern: #"\b(\d{4})-(\d{1,2})-(\d{1,2})\b"#, options: []) {
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, options: [], range: nsRange),
               let fullRange = Range(match.range, in: text),
               let yR = Range(match.range(at: 1), in: text),
               let mR = Range(match.range(at: 2), in: text),
               let dR = Range(match.range(at: 3), in: text),
               let y = Int(text[yR]), let m = Int(text[mR]), let day = Int(text[dR]) {
                if let d = calendar.date(from: DateComponents(year: y, month: m, day: day)) {
                    var remaining = text
                    remaining.replaceSubrange(fullRange, with: " ")
                    return (d, remaining)
                }
            }
        }

        return (nil, text)
    }

    private func resolveWeekday(
        _ targetWeekday: Int,
        qualifier: String?,
        referenceDate: Date,
        calendar: Calendar
    ) -> Date {
        let startToday = calendar.startOfDay(for: referenceDate)
        let currentWD = calendar.component(.weekday, from: startToday)
        var delta = (targetWeekday - currentWD + 7) % 7
        if qualifier == "next" {
            delta = delta == 0 ? 7 : delta + (delta <= 2 ? 7 : 0)
        } else if qualifier == "this" {
            // keep delta 0..6
        } else {
            // Default: if same weekday, push forward 7 days ("push it to Friday" when already Friday, or next occurrence)
            if delta == 0 { delta = 7 }
        }
        return calendar.date(byAdding: .day, value: delta, to: startToday) ?? startToday
    }

    private func resolveOrdinalDay(_ day: Int, referenceDate: Date, calendar: Calendar) -> Date? {
        let startToday = calendar.startOfDay(for: referenceDate)
        let todayDay = calendar.component(.day, from: startToday)
        var comps = calendar.dateComponents([.year, .month], from: startToday)
        if day < todayDay {
            if let nextMonth = calendar.date(byAdding: .month, value: 1, to: startToday) {
                comps = calendar.dateComponents([.year, .month], from: nextMonth)
            }
        }
        comps.day = day
        return calendar.date(from: comps)
    }

    private func resolveMonthDay(
        month: Int,
        day: Int,
        year: Int?,
        referenceDate: Date,
        calendar: Calendar
    ) -> Date? {
        let startToday = calendar.startOfDay(for: referenceDate)
        let currentYear = calendar.component(.year, from: startToday)
        if let explicitYear = year {
            return calendar.date(from: DateComponents(year: explicitYear, month: month, day: day))
        }
        guard let candidate = calendar.date(from: DateComponents(year: currentYear, month: month, day: day)) else {
            return nil
        }
        if candidate < startToday {
            return calendar.date(from: DateComponents(year: currentYear + 1, month: month, day: day))
        }
        return candidate
    }

    private func inferMealTime(from title: String) -> (hour: Int, minute: Int)? {
        let lower = title.lowercased()
        if lower.range(of: #"\bbreakfast\b"#, options: .regularExpression) != nil { return (8, 30) }
        if lower.range(of: #"\bbrunch\b"#, options: .regularExpression) != nil { return (11, 0) }
        if lower.range(of: #"\blunch\b"#, options: .regularExpression) != nil { return (12, 30) }
        if lower.range(of: #"\bcoffee\b"#, options: .regularExpression) != nil { return (10, 0) }
        if lower.range(of: #"\bdinner\b"#, options: .regularExpression) != nil { return (19, 0) }
        return nil
    }

    private func cleanTitle(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip dangling prepositions at the very end ("Dentist on", "Call Mom at", "Meeting to")
        while let range = s.range(of: #"\s+(?:at|on|in|for|until|till|to|from|starting|beginning)$"#, options: [.regularExpression, .caseInsensitive]) {
            s.removeSubrange(range)
        }
        // Strip leading dangling "to " if someone wrote "to Friday"
        if let lead = s.range(of: #"^(?:to|at|on)\s+$"#, options: [.regularExpression, .caseInsensitive]) {
            s.removeSubrange(lead)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func weekdayNumber(for token: String) -> Int? {
        switch token {
        case "sun", "sunday": return 1
        case "mon", "monday": return 2
        case "tue", "tues", "tuesday": return 3
        case "wed", "wednesday": return 4
        case "thu", "thur", "thursday": return 5
        case "fri", "friday": return 6
        case "sat", "saturday": return 7
        default: return nil
        }
    }

    private func monthMap() -> [String: Int] {
        [
            "jan": 1, "january": 1,
            "feb": 2, "february": 2,
            "mar": 3, "march": 3,
            "apr": 4, "april": 4,
            "may": 5,
            "jun": 6, "june": 6,
            "jul": 7, "july": 7,
            "aug": 8, "august": 8,
            "sep": 9, "sept": 9, "september": 9,
            "oct": 10, "october": 10,
            "nov": 11, "november": 11,
            "dec": 12, "december": 12
        ]
    }
}
