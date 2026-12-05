import Foundation

public enum EmptyDayQuotes {
    public static let quotes: [String] = [
        "No plans. Very practical.",
        "Zero meetings. Hero day.",
        "Second coffee approved.",
        "Nap: tentatively scheduled.",
        "Unscheduled. Unbothered.",
        "Mostly sunny, zero appointments.",
        "Touch some grass. Officially.",
        "Nothing on. One more level?",
        "Today's only plan: lunch.",
        "No plans. Suspiciously nice.",
        "Smooth sailing all day.",
        "Empty calendar. Celebrate quietly."
    ]

    public static func quote(for date: Date, calendar: Calendar = .current) -> String {
        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        let year = calendar.component(.year, from: date)
        let index = abs(year * 31 + dayOfYear) % quotes.count
        return quotes[index]
    }
}
