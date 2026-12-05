import Contacts
import Foundation
import ProntoCore

@MainActor
final class ContactsService: ObservableObject {
    @Published private(set) var authorizationStatus: CNAuthorizationStatus
    @Published private(set) var cachedContacts: [ContactMatch] = []

    private let store = CNContactStore()

    init() {
        self.authorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
        if authorizationStatus == .authorized {
            loadContacts()
        }
    }

    func requestAccess() async -> Bool {
        do {
            let granted = try await store.requestAccess(for: .contacts)
            authorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
            if granted {
                loadContacts()
            }
            return granted
        } catch {
            authorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
            return false
        }
    }

    func loadContacts() {
        guard CNContactStore.authorizationStatus(for: .contacts) == .authorized else { return }
        let keys: [CNKeyDescriptor] = [
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactBirthdayKey as CNKeyDescriptor
        ]
        let request = CNContactFetchRequest(keysToFetch: keys)
        var results: [ContactMatch] = []
        do {
            try store.enumerateContacts(with: request) { contact, _ in
                let full = [contact.givenName, contact.familyName]
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                guard !full.isEmpty else { return }
                let email = contact.emailAddresses.first?.value as String?
                let phone = contact.phoneNumbers.first?.value.stringValue
                results.append(ContactMatch(id: contact.identifier, fullName: full, email: email, phone: phone))
            }
            cachedContacts = results.sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
        } catch {
            // Keep existing cache
        }
    }

    func search(_ query: String, limit: Int = 8) -> [ContactMatch] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty {
            return Array(cachedContacts.prefix(limit))
        }
        return Array(cachedContacts.filter {
            $0.fullName.lowercased().contains(q) || ($0.email?.lowercased().contains(q) ?? false)
        }.prefix(limit))
    }

    func resolveFirst(matching query: String) -> ContactMatch? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return nil }
        return cachedContacts.first(where: { $0.fullName.lowercased() == q })
            ?? cachedContacts.first(where: { $0.fullName.lowercased().hasPrefix(q) })
            ?? cachedContacts.first(where: { $0.fullName.lowercased().contains(q) })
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

        try? store.enumerateContacts(with: req) { contact, _ in
            guard let bday = contact.birthday, let month = bday.month, let day = bday.day else { return }
            let full = [contact.givenName, contact.familyName]
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            guard !full.isEmpty else { return }
            let email = contact.emailAddresses.first?.value as String?
            let phone = contact.phoneNumbers.first?.value.stringValue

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
                        birthdayEmail: email,
                        birthdayPhone: phone
                    ))
                }
            }
        }
        return items
    }
}
