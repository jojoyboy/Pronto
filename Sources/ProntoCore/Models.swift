import Foundation

public enum ItemKind: String, Codable, Sendable, Equatable {
    case event
    case reminder
}

public enum InvitationStatus: String, Codable, Sendable, Equatable {
    case none
    case pending
    case accepted
    case tentative
    case declined
}

public enum RecurrenceFrequency: String, Codable, Sendable, Equatable {
    case daily
    case weekly
    case monthly
    case yearly
}

public struct RecurrenceSpec: Codable, Sendable, Equatable {
    public var frequency: RecurrenceFrequency
    public var interval: Int
    /// 1 = Sunday ... 7 = Saturday (Calendar weekday convention)
    public var daysOfWeek: [Int]
    public var description: String

    public init(
        frequency: RecurrenceFrequency,
        interval: Int = 1,
        daysOfWeek: [Int] = [],
        description: String
    ) {
        self.frequency = frequency
        self.interval = interval
        self.daysOfWeek = daysOfWeek
        self.description = description
    }
}

public struct AttendeeInfo: Codable, Sendable, Equatable, Identifiable {
    public var id: String { email ?? name }
    public var name: String
    public var email: String?
    public var status: InvitationStatus
    public var isCurrentUser: Bool

    public init(name: String, email: String? = nil, status: InvitationStatus = .pending, isCurrentUser: Bool = false) {
        self.name = name
        self.email = email
        self.status = status
        self.isCurrentUser = isCurrentUser
    }
}

public struct AttachmentRef: Codable, Sendable, Equatable, Identifiable {
    public var id: String { url.absoluteString }
    public var title: String
    public var url: URL

    public init(title: String, url: URL) {
        self.title = title
        self.url = url
    }
}

public struct CalendarSourceInfo: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var accountTitle: String
    public var colorHex: String
    public var kind: ItemKind
    public var allowsContentModifications: Bool

    public init(
        id: String,
        title: String,
        accountTitle: String,
        colorHex: String,
        kind: ItemKind,
        allowsContentModifications: Bool = true
    ) {
        self.id = id
        self.title = title
        self.accountTitle = accountTitle
        self.colorHex = colorHex
        self.kind = kind
        self.allowsContentModifications = allowsContentModifications
    }
}

public struct CalendarGroup: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var calendarIds: [String]
    public var reminderListIds: [String]
    /// 1...9 shortcut key (`⌘1`..`⌘9`), nil if unassigned
    public var shortcutDigit: Int?

    public init(
        id: UUID = UUID(),
        name: String,
        calendarIds: [String] = [],
        reminderListIds: [String] = [],
        shortcutDigit: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.calendarIds = calendarIds
        self.reminderListIds = reminderListIds
        self.shortcutDigit = shortcutDigit
    }
}

public struct FavoriteTimeZone: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(cityName)|\(identifier)" }
    public var cityName: String
    public var identifier: String

    public init(cityName: String, identifier: String) {
        self.cityName = cityName
        self.identifier = identifier
    }

    public var timeZone: TimeZone? {
        TimeZone(identifier: identifier)
    }
}

public struct CalendarItem: Identifiable, Equatable, Sendable {
    public var id: String
    public var externalIdentifier: String?
    public var kind: ItemKind
    public var title: String
    public var startDate: Date
    public var endDate: Date
    public var isAllDay: Bool
    public var calendarId: String
    public var calendarTitle: String
    public var calendarColorHex: String
    public var location: String?
    public var notes: String?
    public var url: URL?
    public var meetingLink: MeetingLink?
    public var attendees: [AttendeeInfo]
    public var organizerName: String?
    public var selfInvitationStatus: InvitationStatus
    public var isCompleted: Bool
    public var dueDate: Date?
    public var priority: Int
    public var alertOffsets: [TimeInterval]
    public var recurrenceDescription: String?
    public var isRecurring: Bool
    public var timeZoneIdentifier: String?
    public var isBirthday: Bool
    public var birthdayEmail: String?
    public var birthdayPhone: String?
    public var isSpecialDay: Bool
    public var specialDaySubtitle: String?
    public var attachments: [AttachmentRef]

    public init(
        id: String,
        externalIdentifier: String? = nil,
        kind: ItemKind,
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool = false,
        calendarId: String,
        calendarTitle: String,
        calendarColorHex: String,
        location: String? = nil,
        notes: String? = nil,
        url: URL? = nil,
        meetingLink: MeetingLink? = nil,
        attendees: [AttendeeInfo] = [],
        organizerName: String? = nil,
        selfInvitationStatus: InvitationStatus = .none,
        isCompleted: Bool = false,
        dueDate: Date? = nil,
        priority: Int = 0,
        alertOffsets: [TimeInterval] = [],
        recurrenceDescription: String? = nil,
        isRecurring: Bool = false,
        timeZoneIdentifier: String? = nil,
        isBirthday: Bool = false,
        birthdayEmail: String? = nil,
        birthdayPhone: String? = nil,
        isSpecialDay: Bool = false,
        specialDaySubtitle: String? = nil,
        attachments: [AttachmentRef] = []
    ) {
        self.id = id
        self.externalIdentifier = externalIdentifier
        self.kind = kind
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.calendarId = calendarId
        self.calendarTitle = calendarTitle
        self.calendarColorHex = calendarColorHex
        self.location = location
        self.notes = notes
        self.url = url
        self.meetingLink = meetingLink
        self.attendees = attendees
        self.organizerName = organizerName
        self.selfInvitationStatus = selfInvitationStatus
        self.isCompleted = isCompleted
        self.dueDate = dueDate
        self.priority = priority
        self.alertOffsets = alertOffsets
        self.recurrenceDescription = recurrenceDescription
        self.isRecurring = isRecurring
        self.timeZoneIdentifier = timeZoneIdentifier
        self.isBirthday = isBirthday
        self.birthdayEmail = birthdayEmail
        self.birthdayPhone = birthdayPhone
        self.isSpecialDay = isSpecialDay
        self.specialDaySubtitle = specialDaySubtitle
        self.attachments = attachments
    }

    public var isInvitation: Bool {
        selfInvitationStatus == .pending || selfInvitationStatus == .tentative || selfInvitationStatus == .declined
            || (organizerName != nil && selfInvitationStatus != .none)
    }

    public var hasNotes: Bool {
        guard let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return !notes.isEmpty
    }

    public var hasAttachments: Bool {
        !attachments.isEmpty
    }

    public func isOverdue(relativeTo now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard kind == .reminder, !isCompleted, let due = dueDate else { return false }
        let startOfToday = calendar.startOfDay(for: now)
        return due < startOfToday || (due < now && !isAllDay)
    }

    public var duration: TimeInterval {
        max(0, endDate.timeIntervalSince(startDate))
    }
}

public struct ContactMatch: Identifiable, Equatable, Sendable {
    public var id: String
    public var fullName: String
    public var email: String?
    public var phone: String?

    public init(id: String, fullName: String, email: String? = nil, phone: String? = nil) {
        self.id = id
        self.fullName = fullName
        self.email = email
        self.phone = phone
    }
}

public struct ParsedQuickAdd: Equatable, Sendable {
    public var kind: ItemKind
    public var title: String
    public var startDate: Date
    public var endDate: Date
    public var isAllDay: Bool
    public var calendarQuery: String?
    public var personQueries: [PersonMention]
    public var locationQuery: String?
    /// `nil` = default alert, `.some(nil)` = explicit "no alert", `.some(offset)` = offset seconds before start (positive = seconds before)
    public var alertSecondsBefore: TimeInterval??
    public var recurrence: RecurrenceSpec?
    public var notes: String?
    public var url: URL?
    public var timeZoneIdentifier: String?
    public var locationTriggerOnLeave: Bool

    public init(
        kind: ItemKind,
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool = false,
        calendarQuery: String? = nil,
        personQueries: [PersonMention] = [],
        locationQuery: String? = nil,
        alertSecondsBefore: TimeInterval?? = nil,
        recurrence: RecurrenceSpec? = nil,
        notes: String? = nil,
        url: URL? = nil,
        timeZoneIdentifier: String? = nil,
        locationTriggerOnLeave: Bool = false
    ) {
        self.kind = kind
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.calendarQuery = calendarQuery
        self.personQueries = personQueries
        self.locationQuery = locationQuery
        self.alertSecondsBefore = alertSecondsBefore
        self.recurrence = recurrence
        self.notes = notes
        self.url = url
        self.timeZoneIdentifier = timeZoneIdentifier
        self.locationTriggerOnLeave = locationTriggerOnLeave
    }
}

public struct PersonMention: Equatable, Sendable, Identifiable {
    public var id: String { query.lowercased() }
    public var query: String
    public var shouldInvite: Bool

    public init(query: String, shouldInvite: Bool) {
        self.query = query
        self.shouldInvite = shouldInvite
    }
}

public struct PatchDiffLine: Equatable, Sendable, Identifiable {
    public var id: String { "\(label):\(before)->\(after)" }
    public var label: String
    public var before: String
    public var after: String

    public init(label: String, before: String, after: String) {
        self.label = label
        self.before = before
        self.after = after
    }
}

public struct ParsedPatch: Equatable, Sendable {
    public var newTitle: String?
    public var newStartDate: Date?
    public var newEndDate: Date?
    public var newIsAllDay: Bool?
    public var newCalendarQuery: String?
    public var newLocation: String?
    public var newRecurrence: RecurrenceSpec??
    public var newAlertSecondsBefore: TimeInterval??
    public var diffLines: [PatchDiffLine]

    public init(
        newTitle: String? = nil,
        newStartDate: Date? = nil,
        newEndDate: Date? = nil,
        newIsAllDay: Bool? = nil,
        newCalendarQuery: String? = nil,
        newLocation: String? = nil,
        newRecurrence: RecurrenceSpec?? = nil,
        newAlertSecondsBefore: TimeInterval?? = nil,
        diffLines: [PatchDiffLine] = []
    ) {
        self.newTitle = newTitle
        self.newStartDate = newStartDate
        self.newEndDate = newEndDate
        self.newIsAllDay = newIsAllDay
        self.newCalendarQuery = newCalendarQuery
        self.newLocation = newLocation
        self.newRecurrence = newRecurrence
        self.newAlertSecondsBefore = newAlertSecondsBefore
        self.diffLines = diffLines
    }

    public var hasChanges: Bool {
        newTitle != nil || newStartDate != nil || newEndDate != nil || newIsAllDay != nil
            || newCalendarQuery != nil || newLocation != nil || newRecurrence != nil
            || newAlertSecondsBefore != nil
    }
}
