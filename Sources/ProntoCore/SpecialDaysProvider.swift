import Foundation

public enum SpecialDaysProvider {
    /// Generates Pronto's read-only "Special days" items in the given date range:
    /// New Year's Day, Equinoxes/Solstices, local DST transitions (exact minute), Mother's/Father's Day (US/general).
    public static func specialDays(
        from start: Date,
        to end: Date,
        calendar: Calendar = .current,
        timeZone: TimeZone = .current
    ) -> [CalendarItem] {
        var cal = calendar
        cal.timeZone = timeZone
        var items: [CalendarItem] = []

        let startYear = cal.component(.year, from: start)
        let endYear = cal.component(.year, from: end)

        for year in startYear...endYear {
            // New Year's Day
            if let ny = cal.date(from: DateComponents(year: year, month: 1, day: 1)),
               ny >= cal.startOfDay(for: start) && ny <= end {
                items.append(makeSpecialAllDay(
                    id: "special-ny-\(year)",
                    title: "New Year's Day",
                    subtitle: "Special day",
                    date: ny,
                    calendar: cal
                ))
            }

            // Approximate astronomical equinoxes & solstices
            let seasons: [(String, Int, Int, String)] = [
                ("special-vernal-\(year)", 3, 20, "March Equinox"),
                ("special-summer-\(year)", 6, 21, "June Solstice"),
                ("special-autumn-\(year)", 9, 22, "September Equinox"),
                ("special-winter-\(year)", 12, 21, "December Solstice")
            ]
            for (id, m, d, title) in seasons {
                if let date = cal.date(from: DateComponents(year: year, month: m, day: d)),
                   date >= cal.startOfDay(for: start) && date <= end {
                    items.append(makeSpecialAllDay(id: id, title: title, subtitle: "Astronomical season", date: date, calendar: cal))
                }
            }

            // Mother's Day (2nd Sunday of May) & Father's Day (3rd Sunday of June)
            if let mothers = nthWeekday(2, weekday: 1, month: 5, year: year, calendar: cal),
               mothers >= cal.startOfDay(for: start) && mothers <= end {
                items.append(makeSpecialAllDay(id: "special-mothers-\(year)", title: "Mother's Day", subtitle: "Special day", date: mothers, calendar: cal))
            }
            if let fathers = nthWeekday(3, weekday: 1, month: 6, year: year, calendar: cal),
               fathers >= cal.startOfDay(for: start) && fathers <= end {
                items.append(makeSpecialAllDay(id: "special-fathers-\(year)", title: "Father's Day", subtitle: "Special day", date: fathers, calendar: cal))
            }
        }

        // DST transitions in current timezone
        var cursor = start
        var safety = 0
        while cursor < end && safety < 12 {
            safety += 1
            guard let transition = timeZone.nextDaylightSavingTimeTransition(after: cursor),
                  transition <= end else {
                break
            }
            let isDstNow = timeZone.isDaylightSavingTime(for: transition.addingTimeInterval(60))
            let title = isDstNow ? "Clocks spring forward" : "Clocks fall back"
            let df = DateFormatter()
            df.timeZone = timeZone
            df.timeStyle = .short
            let sub = "Daylight saving time change at \(df.string(from: transition))"
            items.append(CalendarItem(
                id: "special-dst-\(Int(transition.timeIntervalSince1970))",
                kind: .event,
                title: title,
                startDate: transition,
                endDate: transition.addingTimeInterval(60),
                isAllDay: false,
                calendarId: "pronto-special-days",
                calendarTitle: "Special days",
                calendarColorHex: "#FF9F0A",
                notes: sub,
                isSpecialDay: true,
                specialDaySubtitle: sub
            ))
            cursor = transition.addingTimeInterval(3600)
        }

        return items
    }

    private static func makeSpecialAllDay(
        id: String,
        title: String,
        subtitle: String,
        date: Date,
        calendar: Calendar
    ) -> CalendarItem {
        let dayStart = calendar.startOfDay(for: date)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
        return CalendarItem(
            id: id,
            kind: .event,
            title: title,
            startDate: dayStart,
            endDate: dayEnd,
            isAllDay: true,
            calendarId: "pronto-special-days",
            calendarTitle: "Special days",
            calendarColorHex: "#FF9F0A",
            notes: subtitle,
            isSpecialDay: true,
            specialDaySubtitle: subtitle
        )
    }

    private static func nthWeekday(_ n: Int, weekday: Int, month: Int, year: Int, calendar: Calendar) -> Date? {
        var comps = DateComponents(year: year, month: month, weekday: weekday, weekdayOrdinal: n)
        comps.hour = 0
        return calendar.date(from: comps)
    }
}
