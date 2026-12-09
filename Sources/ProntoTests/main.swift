import Foundation
import ProntoCore

var failures = 0

func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #file, line: Int = #line) {
    if !condition() {
        fputs("FAIL [\(URL(fileURLWithPath: file).lastPathComponent):\(line)]: \(message)\n", stderr)
        failures += 1
    }
}

func require<T>(_ value: T?, _ message: String, file: String = #file, line: Int = #line) -> T? {
    if value == nil {
        fputs("FAIL [\(URL(fileURLWithPath: file).lastPathComponent):\(line)]: nil value — \(message)\n", stderr)
        failures += 1
    }
    return value
}

let parser = NaturalLanguageParser()
var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(identifier: "UTC")!

func makeRef(_ y: Int = 2026, _ m: Int = 12, _ d: Int = 5, _ h: Int = 10, _ min: Int = 0) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

// 1. Lunch with Gaile Friday 1pm for 90 min
if let p = require(parser.parseQuickAdd("Lunch with Gaile Friday 1pm for 90 min", referenceDate: makeRef(), calendar: cal), "lunch") {
    expect(p.kind == .event, "expected event")
    expect(p.title == "Lunch with Gaile", "title was \(p.title)")
    expect(cal.component(.weekday, from: p.startDate) == 6, "expected Friday")
    expect(cal.component(.hour, from: p.startDate) == 13, "expected 1pm")
    expect(p.endDate.timeIntervalSince(p.startDate) == 5400, "expected 90 min")
    expect(p.personQueries.first?.query == "Gaile", "expected Gaile")
    expect(p.personQueries.first?.shouldInvite == false, "with Gaile should link only")
}

// 2. Coffee @gaile tomorrow 10am #blue bottle
if let p = require(parser.parseQuickAdd("Coffee @gaile tomorrow 10am #blue bottle", referenceDate: makeRef(), calendar: cal), "coffee") {
    expect(p.title == "Coffee", "title was \(p.title)")
    expect(p.personQueries.first?.query == "gaile", "expected gaile")
    expect(p.personQueries.first?.shouldInvite == true, "@gaile should invite")
    expect(p.locationQuery == "blue bottle", "place was \(p.locationQuery ?? "nil")")
    expect(cal.component(.day, from: p.startDate) == 6, "expected Dec 6")
    expect(cal.component(.hour, from: p.startDate) == 10, "expected 10am")
}

// 3. Standup every weekday at 9:30 /work
if let p = require(parser.parseQuickAdd("Standup every weekday at 9:30 /work", referenceDate: makeRef(), calendar: cal), "standup") {
    expect(p.title == "Standup", "title was \(p.title)")
    expect(p.calendarQuery == "work", "calendar was \(p.calendarQuery ?? "nil")")
    expect(p.recurrence?.frequency == .weekly, "expected weekly")
    expect(p.recurrence?.daysOfWeek == [2, 3, 4, 5, 6], "expected Mon-Fri")
    expect(cal.component(.hour, from: p.startDate) == 9, "expected 9h")
    expect(cal.component(.minute, from: p.startDate) == 30, "expected 30m")
}

// 4. Reminder prefixes
if let todo = require(parser.parseQuickAdd("todo pay rent every month on the 1st", referenceDate: makeRef(), calendar: cal), "todo") {
    expect(todo.kind == .reminder, "expected reminder")
    expect(todo.title == "Pay rent", "title was \(todo.title)")
    expect(todo.recurrence?.frequency == .monthly, "expected monthly")
    expect(cal.component(.month, from: todo.startDate) == 1, "expected Jan")
    expect(cal.component(.day, from: todo.startDate) == 1, "expected 1st")
}
if let rem = require(parser.parseQuickAdd("remind me to call Mom tomorrow at 6pm", referenceDate: makeRef(), calendar: cal), "remind") {
    expect(rem.kind == .reminder, "expected reminder")
    expect(rem.title == "Call Mom", "title was \(rem.title)")
    expect(cal.component(.day, from: rem.startDate) == 6, "expected Dec 6")
    expect(cal.component(.hour, from: rem.startDate) == 18, "expected 6pm")
}

// 5. Dentist 18th at 3pm alert 1 hour before
if let p = require(parser.parseQuickAdd("Dentist 18th at 3pm alert 1 hour before", referenceDate: makeRef(), calendar: cal), "dentist") {
    expect(p.title == "Dentist", "title was \(p.title)")
    expect(cal.component(.day, from: p.startDate) == 18, "expected 18th")
    expect(cal.component(.hour, from: p.startDate) == 15, "expected 3pm")
    expect(p.alertSecondsBefore == .some(3600), "expected 3600s alert")
}

// 6. Patch: push it to Friday
do {
    let ref = makeRef(2026, 12, 7, 9, 0)
    let existing = CalendarItem(
        id: "1", kind: .event, title: "Lunch with Gaile",
        startDate: makeRef(2026, 12, 7, 13, 0),
        endDate: makeRef(2026, 12, 7, 14, 30),
        calendarId: "c1", calendarTitle: "Home", calendarColorHex: "#30D158"
    )
    let patch = parser.parsePatch("push it to Friday", against: existing, referenceDate: ref, calendar: cal)
    expect(patch.newTitle == nil, "title should stay unchanged")
    if let ns = require(patch.newStartDate, "newStartDate"), let ne = require(patch.newEndDate, "newEndDate") {
        expect(cal.component(.day, from: ns) == 11, "expected Dec 11")
        expect(cal.component(.hour, from: ns) == 13, "expected 13:00 preserved")
        expect(ne.timeIntervalSince(ns) == 5400, "duration preserved")
    }
}

// 7. Patch: at 4
do {
    let ref = makeRef(2026, 12, 7, 9, 0)
    let existing = CalendarItem(
        id: "2", kind: .event, title: "Standup",
        startDate: makeRef(2026, 12, 9, 10, 0),
        endDate: makeRef(2026, 12, 9, 11, 0),
        calendarId: "c2", calendarTitle: "Work", calendarColorHex: "#BF5AF2"
    )
    let patch = parser.parsePatch("at 4", against: existing, referenceDate: ref, calendar: cal)
    if let ns = require(patch.newStartDate, "newStartDate") {
        expect(cal.component(.day, from: ns) == 9, "day preserved")
        expect(cal.component(.hour, from: ns) == 16, "4pm applied")
        expect(patch.newTitle == nil, "title preserved")
    }
}

// 8. Patch: Team standup at 9:30 & move to Home
do {
    let ref = makeRef(2026, 12, 7, 9, 0)
    let existing = CalendarItem(
        id: "3", kind: .event, title: "Standup",
        startDate: makeRef(2026, 12, 7, 9, 0),
        endDate: makeRef(2026, 12, 7, 9, 30),
        calendarId: "c2", calendarTitle: "Work", calendarColorHex: "#BF5AF2"
    )
    let p1 = parser.parsePatch("Team standup at 9:30", against: existing, referenceDate: ref, calendar: cal)
    expect(p1.newTitle == "Team standup", "title was \(p1.newTitle ?? "nil")")
    expect(p1.newStartDate.map { cal.component(.minute, from: $0) } == 30, "minute 30")

    let p2 = parser.parsePatch("move to Home", against: existing, referenceDate: ref, calendar: cal)
    expect(p2.newCalendarQuery == "Home", "cal was \(p2.newCalendarQuery ?? "nil")")
    expect(p2.newTitle == nil, "title should remain nil")
}

// 9. MeetingLinkDetector
do {
    let zoom = MeetingLinkDetector.detect(url: nil, location: "https://us02web.zoom.us/j/123456789?pwd=abc", notes: nil)
    expect(zoom?.provider == "Zoom", "expected Zoom")
    let meet = MeetingLinkDetector.detect(url: nil, location: nil, notes: "Link: https://meet.google.com/abc-defg-hij")
    expect(meet?.provider == "Meet", "expected Meet")
}

// 10. 24-hour time with contact name
if let p = require(parser.parseQuickAdd("call shiksha at 20:00", referenceDate: makeRef(2026, 12, 7, 18, 0), calendar: cal), "call shiksha") {
    expect(p.title == "call shiksha", "title was \(p.title)")
    expect(cal.component(.hour, from: p.startDate) == 20, "expected 20h")
    expect(cal.component(.minute, from: p.startDate) == 0, "expected 00m")
}
if let p = require(parser.parseQuickAdd("call @shiksha at 20:00", referenceDate: makeRef(2026, 12, 7, 18, 0), calendar: cal), "call @shiksha") {
    expect(p.title == "call", "title was \(p.title)")
    expect(p.personQueries.first?.query == "shiksha", "expected shiksha mention")
    expect(cal.component(.hour, from: p.startDate) == 20, "expected 20h")
}

// 11. Relative time offsets ("in five minutes", "in 15m", "in an hour", "in half an hour")
do {
    let ref = makeRef(2026, 12, 7, 21, 52)
    if let p1 = require(parser.parseQuickAdd("remind me to call @Shiksha in five minutes", referenceDate: ref, calendar: cal), "in five minutes") {
        expect(p1.kind == .reminder, "expected reminder")
        expect(p1.title == "Call", "title was \(p1.title)")
        expect(p1.personQueries.first?.query == "Shiksha", "expected Shiksha")
        expect(cal.component(.hour, from: p1.startDate) == 21, "expected 21h")
        expect(cal.component(.minute, from: p1.startDate) == 57, "expected 57m, got \(cal.component(.minute, from: p1.startDate))")
    }
    if let p2 = require(parser.parseQuickAdd("remind me in 15 minutes to stretch", referenceDate: ref, calendar: cal), "remind me in 15m to") {
        expect(p2.kind == .reminder, "expected reminder")
        expect(p2.title == "Stretch", "title was \(p2.title)")
        expect(cal.component(.hour, from: p2.startDate) == 22, "expected 22h")
        expect(cal.component(.minute, from: p2.startDate) == 7, "expected 07m")
    }
    if let p3 = require(parser.parseQuickAdd("coffee break in half an hour", referenceDate: ref, calendar: cal), "half hour") {
        expect(p3.title == "coffee break", "title was \(p3.title)")
        expect(cal.component(.hour, from: p3.startDate) == 22, "expected 22h")
        expect(cal.component(.minute, from: p3.startDate) == 22, "expected 22m")
    }
}

// 12. Everyday + "between 5 to 7.30" / dot-separated time ranges
do {
    let ref = makeRef(2026, 12, 9, 4, 30)
    if let p1 = require(parser.parseQuickAdd("Wake up Abha everyday between 5 to 7.30 /Calendar", referenceDate: ref, calendar: cal), "everyday range") {
        expect(p1.kind == .event, "expected event")
        expect(p1.title == "Wake up Abha", "title was \(p1.title)")
        expect(p1.calendarQuery == "Calendar", "calendar was \(p1.calendarQuery ?? "nil")")
        expect(p1.recurrence?.frequency == .daily, "expected daily recurrence")
        expect(cal.component(.hour, from: p1.startDate) == 5, "expected 05h, got \(cal.component(.hour, from: p1.startDate))")
        expect(cal.component(.minute, from: p1.startDate) == 0, "expected 00m")
        expect(cal.component(.hour, from: p1.endDate) == 7, "expected 07h, got \(cal.component(.hour, from: p1.endDate))")
        expect(cal.component(.minute, from: p1.endDate) == 30, "expected 30m")
    }
    if let p2 = require(parser.parseQuickAdd("Team sync from 9:30 to 10:30", referenceDate: ref, calendar: cal), "from 9:30 to 10:30") {
        expect(p2.title == "Team sync", "title was \(p2.title)")
        expect(cal.component(.hour, from: p2.startDate) == 9, "expected 09h")
        expect(cal.component(.minute, from: p2.startDate) == 30, "expected 30m")
        expect(cal.component(.hour, from: p2.endDate) == 10, "expected 10h")
        expect(cal.component(.minute, from: p2.endDate) == 30, "expected 30m")
    }
}

// 13. Conversational "Add a daily event starting at 5 am till 8 am to wake up @Abha /Calendar"
do {
    let ref = makeRef(2026, 12, 9, 4, 30)
    if let p = require(parser.parseQuickAdd("Add a daily event starting at 5 am till 8 am to wake up @Abha /Calendar", referenceDate: ref, calendar: cal), "daily wrapper") {
        expect(p.kind == .event, "expected event")
        expect(p.title == "Wake up", "title was \(p.title)")
        expect(p.recurrence?.frequency == .daily, "expected daily recurrence")
        expect(p.calendarQuery == "Calendar", "calendar was \(p.calendarQuery ?? "nil")")
        expect(p.personQueries.first?.query == "Abha", "expected Abha")
        expect(cal.component(.hour, from: p.startDate) == 5, "expected 05h")
        expect(cal.component(.hour, from: p.endDate) == 8, "expected 08h")
    }
}

if failures > 0 {
    fputs("❌ \(failures) test assertion(s) failed.\n", stderr)
    exit(1)
}
print("✅ All ProntoCore tests passed (13 test suites).")
