import Contacts
import Foundation
import ProntoCore

@MainActor
final class ContactsService {
    private(set) var authorizationStatus: CNAuthorizationStatus
    private let store = CNContactStore()

    init() {
        self.authorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
    }

    func requestAccess() async -> Bool {
        do {
            let granted = try await store.requestAccess(for: .contacts)
            authorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
            return granted
        } catch {
            authorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
            return false
        }
    }

    /// Queries Contacts on-demand instead of caching the entire address book in RAM.
    func search(_ query: String, limit: Int = 8) -> [ContactMatch] {
        guard CNContactStore.authorizationStatus(for: .contacts) == .authorized else { return [] }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }

        let keys: [CNKeyDescriptor] = [
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor
        ]
        let predicate = CNContact.predicateForContacts(matchingName: q)
        guard let contacts = try? store.unifiedContacts(matching: predicate, keysToFetch: keys) else {
            return []
        }

        return contacts.prefix(limit).compactMap { contact in
            let full = [contact.givenName, contact.familyName]
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            guard !full.isEmpty else { return nil }
            let email = contact.emailAddresses.first?.value as String?
            let phone = contact.phoneNumbers.first?.value.stringValue
            return ContactMatch(id: contact.identifier, fullName: full, email: email, phone: phone)
        }
    }

    func resolveFirst(matching query: String) -> ContactMatch? {
        search(query, limit: 1).first
    }

    func birthdays(in monthStart: Date, to monthEnd: Date, calendar: Calendar) -> [CalendarItem] {
        guard CNContactStore.authorizationStatus(for: .contacts) == .authorized else { return [] }
        let keys: [CNKeyDescriptor] = [
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactBirthdayKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor
        ]
        let req = CNContactFetchRequest(keysToFetch: keys)
        var items: [CalendarItem] = []

        let startYear = calendar.component(.year, from: monthStart)
        let endYear = calendar.component(.year, from: monthEnd)

        autoreleasepool {
            try? store.enumerateContacts(with: req) { contact, _ in
                guard let bday = contact.birthday, let month = bday.month, let day = bday.day else { return }
                let full = [contact.givenName, contact.familyName]
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                guard !full.isEmpty else { return }

                for year in startYear...endYear {
                    if let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
                       date >= calendar.startOfDay(for: monthStart) && date <= monthEnd {
                        let dayStart = calendar.startOfDay(for: date)
                        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
                        items.append(CalendarItem(
                            id: "bday-\(contact.identifier)-\(year)",
                            kind: .event,
                            title: "\(full)'s Birthday",
                            startDate: dayStart,
                            endDate: dayEnd,
                            isAllDay: true,
                            calendarId: "pronto-birthdays",
                            calendarTitle: "Birthdays",
                            calendarColorHex: "#FF375F",
                            isBirthday: true,
                            birthdayEmail: contact.emailAddresses.first?.value as String?,
                            birthdayPhone: contact.phoneNumbers.first?.value.stringValue
                        ))
                    }
                }
            }
        }
        return items
    }
}
