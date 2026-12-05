import Combine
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
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var theme: AppThemePreference {
        didSet { save() }
    }
    @Published var textSize: PopoverTextSize {
        didSet { save() }
    }
    @Published var menuBarMode: MenuBarDisplayMode {
        didSet { save() }
    }
    @Published var popoverHeight: CGFloat {
        didSet { save() }
    }
    @Published var showTimeZoneSwitcher: Bool {
        didSet { save() }
    }
    @Published var selectedTimeZoneId: String {
        didSet { save() }
    }
    @Published var favoriteTimeZones: [FavoriteTimeZone] {
        didSet { save() }
    }
    @Published var showSpecialDays: Bool {
        didSet { save() }
    }
    @Published var showBirthdays: Bool {
        didSet { save() }
    }
    @Published var showEmptyDayQuotes: Bool {
        didSet { save() }
    }
    @Published var calendarGroups: [CalendarGroup] {
        didSet { save() }
    }
    @Published var activeGroupId: UUID? {
        didSet { save() }
    }
    @Published var globalJoinShortcutEnabled: Bool {
        didSet { save() }
    }
    @Published var autoCheckForUpdates: Bool {
        didSet { save() }
    }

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
            globalJoinShortcutEnabled: globalJoinShortcutEnabled,
            autoCheckForUpdates: autoCheckForUpdates
        )
        if let data = try? JSONEncoder().encode(payload) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}
