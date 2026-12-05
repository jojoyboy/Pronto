import CoreGraphics
import Foundation
import ProntoCore

enum AppThemePreference: String, CaseIterable, Codable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "Match Mac"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

enum PopoverTextSize: String, CaseIterable, Codable, Identifiable {
    case standard
    case large
    case larger

    var id: String { rawValue }
    var label: String {
        switch self {
        case .standard: return "Standard"
        case .large: return "Large"
        case .larger: return "Larger"
        }
    }

    var scale: CGFloat {
        switch self {
        case .standard: return 1.0
        case .large: return 1.12
        case .larger: return 1.24
        }
    }

    var popoverWidth: CGFloat {
        switch self {
        case .standard: return 392
        case .large: return 428
        case .larger: return 464
        }
    }
}

enum MenuBarDisplayMode: String, CaseIterable, Codable, Identifiable {
    case iconAndCountdown
    case iconAndTitleCountdown
    case iconOnly

    var id: String { rawValue }
    var label: String {
        switch self {
        case .iconAndCountdown: return "Countdown only (14m)"
        case .iconAndTitleCountdown: return "Title + countdown (Standup in 14m)"
        case .iconOnly: return "Icon only"
        }
    }
}

@MainActor
final class AppSettings {
    static let shared = AppSettings()

    var theme: AppThemePreference { didSet { save() } }
    var textSize: PopoverTextSize { didSet { save() } }
    var menuBarMode: MenuBarDisplayMode { didSet { save() } }
    var popoverHeight: CGFloat { didSet { save() } }
    var showTimeZoneSwitcher: Bool { didSet { save() } }
    var selectedTimeZoneId: String { didSet { save() } }
    var favoriteTimeZones: [FavoriteTimeZone] { didSet { save() } }
    var showSpecialDays: Bool { didSet { save() } }
    var showBirthdays: Bool { didSet { save() } }
    var showEmptyDayQuotes: Bool { didSet { save() } }
    var calendarGroups: [CalendarGroup] { didSet { save() } }
    var activeGroupId: UUID? { didSet { save() } }
    var hiddenCalendarIds: Set<String> { didSet { save() } }
    var globalJoinShortcutEnabled: Bool { didSet { save() } }
    var autoCheckForUpdates: Bool { didSet { save() } }

    private struct Stored: Codable {
        var theme: AppThemePreference
        var textSize: PopoverTextSize
        var menuBarMode: MenuBarDisplayMode
        var popoverHeight: CGFloat
        var showTimeZoneSwitcher: Bool
        var selectedTimeZoneId: String
        var favoriteTimeZones: [FavoriteTimeZone]
        var showSpecialDays: Bool
        var showBirthdays: Bool
        var showEmptyDayQuotes: Bool
        var calendarGroups: [CalendarGroup]
        var activeGroupId: UUID?
        var hiddenCalendarIds: [String]?
        var globalJoinShortcutEnabled: Bool
        var autoCheckForUpdates: Bool?
    }

    private let defaultsKey = "ProntoSettingsV1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(Stored.self, from: data) {
            self.theme = decoded.theme
            self.textSize = decoded.textSize
            self.menuBarMode = decoded.menuBarMode
            self.popoverHeight = min(880, max(460, decoded.popoverHeight))
            self.showTimeZoneSwitcher = decoded.showTimeZoneSwitcher
            self.selectedTimeZoneId = decoded.selectedTimeZoneId
            self.favoriteTimeZones = decoded.favoriteTimeZones
            self.showSpecialDays = decoded.showSpecialDays
            self.showBirthdays = decoded.showBirthdays
            self.showEmptyDayQuotes = decoded.showEmptyDayQuotes
            self.calendarGroups = decoded.calendarGroups
            self.activeGroupId = decoded.activeGroupId
            self.hiddenCalendarIds = Set(decoded.hiddenCalendarIds ?? [])
            self.globalJoinShortcutEnabled = decoded.globalJoinShortcutEnabled
            self.autoCheckForUpdates = decoded.autoCheckForUpdates ?? true
        } else {
            self.theme = .system
            self.textSize = .standard
            self.menuBarMode = .iconAndTitleCountdown
            self.popoverHeight = 620
            self.showTimeZoneSwitcher = true
            self.selectedTimeZoneId = TimeZone.current.identifier
            self.favoriteTimeZones = Array(CityTimeZones.defaultFavorites.prefix(5))
            self.showSpecialDays = true
            self.showBirthdays = true
            self.showEmptyDayQuotes = true
            self.calendarGroups = []
            self.activeGroupId = nil
            self.hiddenCalendarIds = []
            self.globalJoinShortcutEnabled = true
            self.autoCheckForUpdates = true
        }
    }

    var activeGroup: CalendarGroup? {
        guard let activeGroupId else { return nil }
        return calendarGroups.first(where: { $0.id == activeGroupId })
    }

    var activeTimeZone: TimeZone {
        guard showTimeZoneSwitcher else { return .current }
        return TimeZone(identifier: selectedTimeZoneId) ?? .current
    }

    func stepTextSize(delta: Int) {
        let all = PopoverTextSize.allCases
        guard let idx = all.firstIndex(of: textSize) else { return }
        let next = min(all.count - 1, max(0, idx + delta))
        textSize = all[next]
    }

    func selectGroup(byShortcutDigit digit: Int) {
        if digit == 0 {
            activeGroupId = nil
            return
        }
        if let match = calendarGroups.first(where: { $0.shortcutDigit == digit }) {
            activeGroupId = match.id
        } else if digit == 1 {
            activeGroupId = nil
        }
    }

    func isSourceVisible(id: String, isEvent: Bool) -> Bool {
        if let group = activeGroup {
            let ids = isEvent ? group.calendarIds : group.reminderListIds
            return ids.isEmpty || ids.contains(id)
        }
        return !hiddenCalendarIds.contains(id)
    }

    /// Converts any active group filter into explicit `hiddenCalendarIds` before toggling an individual source.
    func materializeActiveGroup(allCalendarIds: [String], allReminderListIds: [String]) {
        guard let group = activeGroup else { return }
        var hidden = Set<String>()
        if !group.calendarIds.isEmpty {
            for calId in allCalendarIds where !group.calendarIds.contains(calId) {
                hidden.insert(calId)
            }
        }
        if !group.reminderListIds.isEmpty {
            for listId in allReminderListIds where !group.reminderListIds.contains(listId) {
                hidden.insert(listId)
            }
        }
        activeGroupId = nil
        hiddenCalendarIds = hidden
    }

    func setSourceVisible(id: String, visible: Bool, allCalendarIds: [String], allReminderListIds: [String]) {
        materializeActiveGroup(allCalendarIds: allCalendarIds, allReminderListIds: allReminderListIds)
        var updated = hiddenCalendarIds
        if visible {
            updated.remove(id)
        } else {
            updated.insert(id)
        }
        hiddenCalendarIds = updated
    }

    func isolateSource(id: String, allCalendarIds: [String], allReminderListIds: [String]) {
        activeGroupId = nil
        var hidden = Set(allCalendarIds + allReminderListIds)
        hidden.remove(id)
        hiddenCalendarIds = hidden
    }

    func showAllSources() {
        activeGroupId = nil
        hiddenCalendarIds = []
    }

    func hideAllSources(allCalendarIds: [String], allReminderListIds: [String]) {
        activeGroupId = nil
        hiddenCalendarIds = Set(allCalendarIds + allReminderListIds)
    }

    private func save() {
        let payload = Stored(
            theme: theme,
            textSize: textSize,
            menuBarMode: menuBarMode,
            popoverHeight: popoverHeight,
            showTimeZoneSwitcher: showTimeZoneSwitcher,
            selectedTimeZoneId: selectedTimeZoneId,
            favoriteTimeZones: favoriteTimeZones,
            showSpecialDays: showSpecialDays,
            showBirthdays: showBirthdays,
            showEmptyDayQuotes: showEmptyDayQuotes,
            calendarGroups: calendarGroups,
            activeGroupId: activeGroupId,
            hiddenCalendarIds: Array(hiddenCalendarIds),
            globalJoinShortcutEnabled: globalJoinShortcutEnabled,
            autoCheckForUpdates: autoCheckForUpdates
        )
        if let data = try? JSONEncoder().encode(payload) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
        NotificationCenter.default.post(name: .prontoSettingsChanged, object: nil)
    }
}

extension Notification.Name {
    static let prontoSettingsChanged = Notification.Name("ProntoSettingsChanged")
    static let prontoItemsChanged = Notification.Name("ProntoItemsChanged")
}
