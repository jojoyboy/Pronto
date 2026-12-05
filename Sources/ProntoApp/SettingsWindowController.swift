import AppKit
import Contacts
import EventKit
import ProntoCore

@MainActor
final class SettingsWindowController: NSWindowController, NSTextFieldDelegate, NSWindowDelegate {
    var onWindowClosed: (() -> Void)?
    private let settings: AppSettings
    private let eventKit: EventKitManager
    private let contacts: ContactsService
    private let onHotkeysChanged: () -> Void

    private let menuBarPopup = NSPopUpButton()
    private let textSizePopup = NSPopUpButton()
    private let themePopup = NSPopUpButton()
    private let globalJoinCheckbox = NSButton(checkboxWithTitle: "Enable global Join Meeting shortcut (⌥⌘J)", target: nil, action: nil)
    private let autoUpdateCheckbox = NSButton(checkboxWithTitle: "Automatically check for updates", target: nil, action: nil)

    // Groups tab
    private let groupsPopup = NSPopUpButton()
    private let newGroupField = NSTextField()
    private let groupShortcutPopup = NSPopUpButton()
    private let groupCalsStack = NSStackView()

    // Time zones tab
    private let tzEnabledCheckbox = NSButton(checkboxWithTitle: "Show time zone switcher next to the day's list", target: nil, action: nil)
    private let tzSearchField = NSTextField()
    private let tzFavoritesStack = NSStackView()
    private let tzResultsStack = NSStackView()

    // Special days & Access tab
    private let specialDaysCheckbox = NSButton(checkboxWithTitle: "Show Special Days (solstices, equinoxes, DST clock changes)", target: nil, action: nil)
    private let birthdaysCheckbox = NSButton(checkboxWithTitle: "Show Birthdays from Contacts", target: nil, action: nil)
    private let quotesCheckbox = NSButton(checkboxWithTitle: "Show witty lines on empty days", target: nil, action: nil)
    private let calAccessStatusLabel = NSTextField(labelWithString: "")
    private let remAccessStatusLabel = NSTextField(labelWithString: "")
    private let contactsAccessStatusLabel = NSTextField(labelWithString: "")

    private let tabView = NSTabView(frame: NSRect(x: 0, y: 0, width: 580, height: 450))
    private var selectedGroupId: UUID?

    init(
        settings: AppSettings,
        eventKit: EventKitManager,
        contacts: ContactsService,
        onHotkeysChanged: @escaping () -> Void
    ) {
        self.settings = settings
        self.eventKit = eventKit
        self.contacts = contacts
        self.onHotkeysChanged = onHotkeysChanged

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 450),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Pronto Settings"
        win.center()
        win.isReleasedWhenClosed = false
        super.init(window: win)
        win.delegate = self

        buildTabs()
        reloadAll()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildTabs() {
        tabView.tabViewType = .topTabsBezelBorder

        tabView.addTabViewItem(makeTab(title: "General", view: buildGeneralTab()))
        tabView.addTabViewItem(makeTab(title: "Calendars", view: buildGroupsTab()))
        tabView.addTabViewItem(makeTab(title: "Time Zones", view: buildTimeZonesTab()))
        tabView.addTabViewItem(makeTab(title: "Special Days & Access", view: buildAccessTab()))

        window?.contentView = tabView
    }

    func selectTab(index: Int) {
        if index >= 0 && index < tabView.numberOfTabViewItems {
            tabView.selectTabViewItem(at: index)
        }
    }

    private func makeTab(title: String, view: NSView) -> NSTabViewItem {
        let item = NSTabViewItem(identifier: title)
        item.label = title
        item.view = view
        return item
    }

    // MARK: - General Tab

    private func buildGeneralTab() -> NSView {
        let root = FlippedView()

        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 12
        header.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.image = NSApp.applicationIconImage
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 48).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 48).isActive = true

        let titleCol = NSStackView()
        titleCol.orientation = .vertical
        titleCol.alignment = .leading
        titleCol.spacing = 2
        let appTitle = NSTextField(labelWithString: "Pronto  v\(UpdateManager.currentAppVersion)")
        appTitle.font = .systemFont(ofSize: 16, weight: .bold)
        let appSub = NSTextField(labelWithString: "Fast, natural-language calendar & reminders in your menu bar")
        appSub.font = .systemFont(ofSize: 11.5)
        appSub.textColor = .secondaryLabelColor
        titleCol.addArrangedSubview(appTitle)
        titleCol.addArrangedSubview(appSub)

        header.addArrangedSubview(iconView)
        header.addArrangedSubview(titleCol)
        root.addSubview(header)

        let checkUpdatesBtn = NSButton(title: "Check for Updates…", target: self, action: #selector(checkForUpdatesClicked))
        checkUpdatesBtn.bezelStyle = .rounded
        checkUpdatesBtn.controlSize = .small

        let updatesRow = NSStackView(views: [autoUpdateCheckbox, checkUpdatesBtn])
        updatesRow.orientation = .horizontal
        updatesRow.spacing = 12
        updatesRow.alignment = .centerY

        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Menu bar:"), menuBarPopup],
            [NSTextField(labelWithString: "Text size:"), textSizePopup],
            [NSTextField(labelWithString: "Appearance:"), themePopup],
            [NSTextField(labelWithString: "Open Pronto:"), NSTextField(labelWithString: "⌥⌘N")],
            [NSGridCell.emptyContentView, globalJoinCheckbox],
            [NSTextField(labelWithString: "Updates:"), updatesRow]
        ])
        grid.rowSpacing = 14
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(grid)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            header.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -24),
            grid.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 18),
            grid.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -24)
        ])

        menuBarPopup.removeAllItems()
        for mode in MenuBarDisplayMode.allCases {
            menuBarPopup.addItem(withTitle: mode.label)
            menuBarPopup.lastItem?.representedObject = mode.rawValue
        }
        menuBarPopup.target = self
        menuBarPopup.action = #selector(generalChanged)

        textSizePopup.removeAllItems()
        for sz in PopoverTextSize.allCases {
            textSizePopup.addItem(withTitle: sz.label)
            textSizePopup.lastItem?.representedObject = sz.rawValue
        }
        textSizePopup.target = self
        textSizePopup.action = #selector(generalChanged)

        themePopup.removeAllItems()
        for t in AppThemePreference.allCases {
            themePopup.addItem(withTitle: t.label)
            themePopup.lastItem?.representedObject = t.rawValue
        }
        themePopup.target = self
        themePopup.action = #selector(generalChanged)

        globalJoinCheckbox.target = self
        globalJoinCheckbox.action = #selector(generalChanged)

        autoUpdateCheckbox.target = self
        autoUpdateCheckbox.action = #selector(generalChanged)

        return root
    }

    @objc private func checkForUpdatesClicked() {
        Task { await UpdateManager.shared.checkForUpdates(userInitiated: true) }
    }

    @objc private func generalChanged() {
        if let raw = menuBarPopup.selectedItem?.representedObject as? String,
           let mode = MenuBarDisplayMode(rawValue: raw) {
            settings.menuBarMode = mode
        }
        if let raw = textSizePopup.selectedItem?.representedObject as? String,
           let sz = PopoverTextSize(rawValue: raw) {
            settings.textSize = sz
        }
        if let raw = themePopup.selectedItem?.representedObject as? String,
           let th = AppThemePreference(rawValue: raw) {
            settings.theme = th
        }
        settings.globalJoinShortcutEnabled = (globalJoinCheckbox.state == .on)
        let autoCheck = (autoUpdateCheckbox.state == .on)
        if settings.autoCheckForUpdates != autoCheck {
            settings.autoCheckForUpdates = autoCheck
            UpdateManager.shared.configureAutoCheck(enabled: autoCheck)
        }
        applyWindowAppearance()
        onHotkeysChanged()
        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
    }

    private func applyWindowAppearance() {
        switch settings.theme {
        case .system: window?.appearance = nil
        case .light: window?.appearance = NSAppearance(named: .aqua)
        case .dark: window?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    // MARK: - Calendars & Groups Tab

    private func buildGroupsTab() -> NSView {
        let root = FlippedView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18)
        ])

        // Create group bar
        let createRow = NSStackView()
        createRow.orientation = .horizontal
        createRow.spacing = 8
        newGroupField.placeholderString = "New group name (e.g. Work, Home)"
        let addBtn = NSButton(title: "Create Group", target: self, action: #selector(createGroupClicked))
        addBtn.bezelStyle = .rounded
        createRow.addArrangedSubview(newGroupField)
        createRow.addArrangedSubview(addBtn)
        stack.addArrangedSubview(createRow)
        createRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // Pick group + shortcut + delete
        let selectRow = NSStackView()
        selectRow.orientation = .horizontal
        selectRow.spacing = 8
        groupsPopup.target = self
        groupsPopup.action = #selector(groupSelected)
        groupShortcutPopup.target = self
        groupShortcutPopup.action = #selector(groupShortcutChanged)
        let delBtn = NSButton(title: "Delete Group", target: self, action: #selector(deleteGroupClicked))
        delBtn.bezelStyle = .rounded
        selectRow.addArrangedSubview(NSTextField(labelWithString: "Edit group:"))
        selectRow.addArrangedSubview(groupsPopup)
        selectRow.addArrangedSubview(NSTextField(labelWithString: "Shortcut:"))
        selectRow.addArrangedSubview(groupShortcutPopup)
        selectRow.addArrangedSubview(NSView())
        selectRow.addArrangedSubview(delBtn)
        stack.addArrangedSubview(selectRow)
        selectRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        groupCalsStack.orientation = .vertical
        groupCalsStack.alignment = .leading
        groupCalsStack.spacing = 6
        groupCalsStack.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(groupCalsStack)
        scroll.documentView = doc
        stack.addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 230).isActive = true

        NSLayoutConstraint.activate([
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            groupCalsStack.topAnchor.constraint(equalTo: doc.topAnchor, constant: 8),
            groupCalsStack.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: 10),
            groupCalsStack.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -10),
            groupCalsStack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -8)
        ])

        return root
    }

    @objc private func createGroupClicked() {
        let name = newGroupField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let digit = settings.calendarGroups.count < 9 ? settings.calendarGroups.count + 1 : nil
        let grp = CalendarGroup(name: name, shortcutDigit: digit)
        settings.calendarGroups.append(grp)
        selectedGroupId = grp.id
        newGroupField.stringValue = ""
        reloadGroupsTab()
        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
    }

    @objc private func groupSelected() {
        if let idStr = groupsPopup.selectedItem?.representedObject as? String, let uuid = UUID(uuidString: idStr) {
            selectedGroupId = uuid
        }
        reloadGroupsTab()
    }

    @objc private func groupShortcutChanged() {
        guard let idx = settings.calendarGroups.firstIndex(where: { $0.id == selectedGroupId }) else { return }
        settings.calendarGroups[idx].shortcutDigit = groupShortcutPopup.selectedItem?.representedObject as? Int
        reloadGroupsTab()
    }

    @objc private func deleteGroupClicked() {
        guard let idx = settings.calendarGroups.firstIndex(where: { $0.id == selectedGroupId }) else { return }
        let removed = settings.calendarGroups.remove(at: idx).id
        if settings.activeGroupId == removed { settings.activeGroupId = nil }
        selectedGroupId = settings.calendarGroups.first?.id
        reloadGroupsTab()
        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
    }

    @objc private func groupCalToggled(_ sender: NSButton) {
        guard let idx = settings.calendarGroups.firstIndex(where: { $0.id == selectedGroupId }),
              let raw = sender.identifier?.rawValue else { return }
        if raw.hasPrefix("ev:") {
            let calId = String(raw.dropFirst(3))
            if sender.state == .on {
                if !settings.calendarGroups[idx].calendarIds.contains(calId) {
                    settings.calendarGroups[idx].calendarIds.append(calId)
                }
            } else {
                settings.calendarGroups[idx].calendarIds.removeAll { $0 == calId }
            }
        } else if raw.hasPrefix("rem:") {
            let listId = String(raw.dropFirst(4))
            if sender.state == .on {
                if !settings.calendarGroups[idx].reminderListIds.contains(listId) {
                    settings.calendarGroups[idx].reminderListIds.append(listId)
                }
            } else {
                settings.calendarGroups[idx].reminderListIds.removeAll { $0 == listId }
            }
        }
        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
    }

    // MARK: - Time Zones Tab

    private func buildTimeZonesTab() -> NSView {
        let root = FlippedView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18)
        ])

        tzEnabledCheckbox.target = self
        tzEnabledCheckbox.action = #selector(tzToggleChanged)
        stack.addArrangedSubview(tzEnabledCheckbox)

        let split = NSStackView()
        split.orientation = .horizontal
        split.distribution = .fillEqually
        split.spacing = 12
        stack.addArrangedSubview(split)
        split.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // Left: favorites
        let leftCol = NSStackView()
        leftCol.orientation = .vertical
        leftCol.alignment = .leading
        leftCol.spacing = 6
        leftCol.addArrangedSubview(NSTextField(labelWithString: "Favorite Cities"))
        let favScroll = NSScrollView()
        favScroll.hasVerticalScroller = true
        favScroll.autohidesScrollers = true
        favScroll.borderType = .bezelBorder
        let favDoc = FlippedView()
        favDoc.translatesAutoresizingMaskIntoConstraints = false
        tzFavoritesStack.orientation = .vertical
        tzFavoritesStack.alignment = .leading
        tzFavoritesStack.spacing = 6
        tzFavoritesStack.translatesAutoresizingMaskIntoConstraints = false
        favDoc.addSubview(tzFavoritesStack)
        favScroll.documentView = favDoc
        leftCol.addArrangedSubview(favScroll)
        favScroll.widthAnchor.constraint(equalTo: leftCol.widthAnchor).isActive = true
        NSLayoutConstraint.activate([
            favDoc.widthAnchor.constraint(equalTo: favScroll.contentView.widthAnchor),
            tzFavoritesStack.topAnchor.constraint(equalTo: favDoc.topAnchor, constant: 8),
            tzFavoritesStack.leadingAnchor.constraint(equalTo: favDoc.leadingAnchor, constant: 8),
            tzFavoritesStack.trailingAnchor.constraint(equalTo: favDoc.trailingAnchor, constant: -8),
            tzFavoritesStack.bottomAnchor.constraint(equalTo: favDoc.bottomAnchor, constant: -8)
        ])

        // Right: search & add
        let rightCol = NSStackView()
        rightCol.orientation = .vertical
        rightCol.alignment = .leading
        rightCol.spacing = 6
        tzSearchField.placeholderString = "Search city (e.g. Dubai, Tokyo)…"
        tzSearchField.delegate = self
        tzSearchField.target = self
        tzSearchField.action = #selector(tzSearchChanged)
        rightCol.addArrangedSubview(tzSearchField)
        tzSearchField.widthAnchor.constraint(equalTo: rightCol.widthAnchor).isActive = true

        let resScroll = NSScrollView()
        resScroll.hasVerticalScroller = true
        resScroll.autohidesScrollers = true
        resScroll.borderType = .bezelBorder
        let resDoc = FlippedView()
        resDoc.translatesAutoresizingMaskIntoConstraints = false
        tzResultsStack.orientation = .vertical
        tzResultsStack.alignment = .leading
        tzResultsStack.spacing = 6
        tzResultsStack.translatesAutoresizingMaskIntoConstraints = false
        resDoc.addSubview(tzResultsStack)
        resScroll.documentView = resDoc
        rightCol.addArrangedSubview(resScroll)
        resScroll.widthAnchor.constraint(equalTo: rightCol.widthAnchor).isActive = true
        NSLayoutConstraint.activate([
            resDoc.widthAnchor.constraint(equalTo: resScroll.contentView.widthAnchor),
            tzResultsStack.topAnchor.constraint(equalTo: resDoc.topAnchor, constant: 8),
            tzResultsStack.leadingAnchor.constraint(equalTo: resDoc.leadingAnchor, constant: 8),
            tzResultsStack.trailingAnchor.constraint(equalTo: resDoc.trailingAnchor, constant: -8),
            tzResultsStack.bottomAnchor.constraint(equalTo: resDoc.bottomAnchor, constant: -8)
        ])

        split.addArrangedSubview(leftCol)
        split.addArrangedSubview(rightCol)
        split.heightAnchor.constraint(greaterThanOrEqualToConstant: 280).isActive = true
        return root
    }

    @objc private func tzToggleChanged() {
        settings.showTimeZoneSwitcher = (tzEnabledCheckbox.state == .on)
        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
    }

    @objc private func tzSearchChanged() {
        reloadTimeZonesTab()
    }

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSTextField) === tzSearchField {
            reloadTimeZonesTab()
        }
    }

    @objc private func addFavoriteTZ(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue else { return }
        let parts = raw.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return }
        if !settings.favoriteTimeZones.contains(where: { $0.identifier == parts[1] }) {
            settings.favoriteTimeZones.append(FavoriteTimeZone(cityName: parts[0], identifier: parts[1]))
            reloadTimeZonesTab()
            NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
        }
    }

    @objc private func removeFavoriteTZ(_ sender: NSButton) {
        guard let tzId = sender.identifier?.rawValue else { return }
        settings.favoriteTimeZones.removeAll { $0.id == tzId }
        reloadTimeZonesTab()
        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
    }

    // MARK: - Special Days & Access Tab

    private func buildAccessTab() -> NSView {
        let root = FlippedView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24)
        ])

        for cb in [specialDaysCheckbox, birthdaysCheckbox, quotesCheckbox] {
            cb.target = self
            cb.action = #selector(specialTogglesChanged)
            stack.addArrangedSubview(cb)
        }

        let sep = NSBox()
        sep.boxType = .separator
        stack.addArrangedSubview(sep)
        sep.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let permHeader = NSTextField(labelWithString: "macOS Permissions")
        permHeader.font = .systemFont(ofSize: 13, weight: .bold)
        stack.addArrangedSubview(permHeader)

        stack.addArrangedSubview(makePermissionRow(title: "Calendars", statusLabel: calAccessStatusLabel, action: #selector(grantCalendars)))
        stack.addArrangedSubview(makePermissionRow(title: "Reminders", statusLabel: remAccessStatusLabel, action: #selector(grantReminders)))
        stack.addArrangedSubview(makePermissionRow(title: "Contacts", statusLabel: contactsAccessStatusLabel, action: #selector(grantContacts)))

        return root
    }

    private func makePermissionRow(title: String, statusLabel: NSTextField, action: Selector) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 12
        let lbl = NSTextField(labelWithString: title)
        lbl.translatesAutoresizingMaskIntoConstraints = false
        lbl.widthAnchor.constraint(equalToConstant: 90).isActive = true
        let btn = NSButton(title: "Request Access", target: self, action: action)
        btn.bezelStyle = .rounded
        btn.controlSize = .small
        row.addArrangedSubview(lbl)
        row.addArrangedSubview(statusLabel)
        row.addArrangedSubview(NSView())
        row.addArrangedSubview(btn)
        return row
    }

    @objc private func specialTogglesChanged() {
        settings.showSpecialDays = (specialDaysCheckbox.state == .on)
        settings.showBirthdays = (birthdaysCheckbox.state == .on)
        settings.showEmptyDayQuotes = (quotesCheckbox.state == .on)
        Task {
            await eventKit.refresh(anchorMonth: Date())
            NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
        }
    }

    @objc private func grantCalendars() {
        Task { _ = await eventKit.requestEventsAccess(); reloadAccessTab() }
    }

    @objc private func grantReminders() {
        Task { _ = await eventKit.requestRemindersAccess(); reloadAccessTab() }
    }

    @objc private func grantContacts() {
        Task { _ = await contacts.requestAccess(); reloadAccessTab() }
    }

    // MARK: - Reloading

    func reloadAll() {
        applyWindowAppearance()
        if let idx = MenuBarDisplayMode.allCases.firstIndex(of: settings.menuBarMode) {
            menuBarPopup.selectItem(at: idx)
        }
        if let idx = PopoverTextSize.allCases.firstIndex(of: settings.textSize) {
            textSizePopup.selectItem(at: idx)
        }
        if let idx = AppThemePreference.allCases.firstIndex(of: settings.theme) {
            themePopup.selectItem(at: idx)
        }
        globalJoinCheckbox.state = settings.globalJoinShortcutEnabled ? .on : .off
        autoUpdateCheckbox.state = settings.autoCheckForUpdates ? .on : .off

        reloadGroupsTab()
        reloadTimeZonesTab()
        reloadAccessTab()
    }

    func windowWillClose(_ notification: Notification) {
        onWindowClosed?()
    }

    private func reloadGroupsTab() {
        groupsPopup.removeAllItems()
        if selectedGroupId == nil {
            selectedGroupId = settings.calendarGroups.first?.id
        }
        for grp in settings.calendarGroups {
            groupsPopup.addItem(withTitle: grp.name)
            groupsPopup.lastItem?.representedObject = grp.id.uuidString
            if grp.id == selectedGroupId {
                groupsPopup.select(groupsPopup.lastItem)
            }
        }

        groupShortcutPopup.removeAllItems()
        groupShortcutPopup.addItem(withTitle: "None")
        groupShortcutPopup.lastItem?.representedObject = nil
        for d in 1...9 {
            groupShortcutPopup.addItem(withTitle: "⌘\(d)")
            groupShortcutPopup.lastItem?.representedObject = d
        }

        groupCalsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let grp = settings.calendarGroups.first(where: { $0.id == selectedGroupId }) else {
            let empty = NSTextField(labelWithString: "Create a group above (e.g. Work or Home) and pick its calendars.")
            empty.textColor = .secondaryLabelColor
            groupCalsStack.addArrangedSubview(empty)
            return
        }

        if let digit = grp.shortcutDigit {
            groupShortcutPopup.selectItem(at: digit)
        } else {
            groupShortcutPopup.selectItem(at: 0)
        }

        let calHeader = NSTextField(labelWithString: "Calendars")
        calHeader.font = .systemFont(ofSize: 11.5, weight: .bold)
        groupCalsStack.addArrangedSubview(calHeader)
        for cal in eventKit.calendars {
            let cb = NSButton(checkboxWithTitle: "\(cal.title) (\(cal.accountTitle))", target: self, action: #selector(groupCalToggled(_:)))
            cb.identifier = NSUserInterfaceItemIdentifier("ev:\(cal.id)")
            cb.state = grp.calendarIds.contains(cal.id) ? .on : .off
            groupCalsStack.addArrangedSubview(cb)
        }

        let remHeader = NSTextField(labelWithString: "Reminder Lists")
        remHeader.font = .systemFont(ofSize: 11.5, weight: .bold)
        groupCalsStack.addArrangedSubview(remHeader)
        for list in eventKit.reminderLists {
            let cb = NSButton(checkboxWithTitle: list.title, target: self, action: #selector(groupCalToggled(_:)))
            cb.identifier = NSUserInterfaceItemIdentifier("rem:\(list.id)")
            cb.state = grp.reminderListIds.contains(list.id) ? .on : .off
            groupCalsStack.addArrangedSubview(cb)
        }
    }

    private func reloadTimeZonesTab() {
        tzEnabledCheckbox.state = settings.showTimeZoneSwitcher ? .on : .off

        tzFavoritesStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for fav in settings.favoriteTimeZones {
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 6
            let lbl = NSTextField(labelWithString: "\(fav.cityName) (\(CityTimeZones.formattedOffset(for: fav.identifier)))")
            lbl.font = .systemFont(ofSize: 11.5)
            lbl.lineBreakMode = .byTruncatingTail
            lbl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let rmBtn = NSButton(title: "Remove", target: self, action: #selector(removeFavoriteTZ(_:)))
            rmBtn.identifier = NSUserInterfaceItemIdentifier(fav.id)
            rmBtn.bezelStyle = .rounded
            rmBtn.controlSize = .mini
            rmBtn.setContentHuggingPriority(.required, for: .horizontal)
            rmBtn.setContentCompressionResistancePriority(.required, for: .horizontal)
            row.addArrangedSubview(lbl)
            row.addArrangedSubview(NSView())
            row.addArrangedSubview(rmBtn)
            tzFavoritesStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: tzFavoritesStack.widthAnchor).isActive = true
        }

        tzResultsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for match in CityTimeZones.search(tzSearchField.stringValue, limit: 25) {
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 6
            let lbl = NSTextField(labelWithString: "\(match.cityName) · \(CityTimeZones.formattedOffset(for: match.identifier))")
            lbl.font = .systemFont(ofSize: 11.5)
            lbl.lineBreakMode = .byTruncatingTail
            lbl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let alreadyAdded = settings.favoriteTimeZones.contains(where: { $0.identifier == match.identifier })
            let addBtn = NSButton(title: alreadyAdded ? "Added" : "Add", target: self, action: #selector(addFavoriteTZ(_:)))
            addBtn.identifier = NSUserInterfaceItemIdentifier("\(match.cityName)|\(match.identifier)")
            addBtn.bezelStyle = .rounded
            addBtn.controlSize = .mini
            addBtn.isEnabled = !alreadyAdded
            addBtn.setContentHuggingPriority(.required, for: .horizontal)
            addBtn.setContentCompressionResistancePriority(.required, for: .horizontal)
            row.addArrangedSubview(lbl)
            row.addArrangedSubview(NSView())
            row.addArrangedSubview(addBtn)
            tzResultsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: tzResultsStack.widthAnchor).isActive = true
        }
    }

    private func reloadAccessTab() {
        specialDaysCheckbox.state = settings.showSpecialDays ? .on : .off
        birthdaysCheckbox.state = settings.showBirthdays ? .on : .off
        quotesCheckbox.state = settings.showEmptyDayQuotes ? .on : .off

        calAccessStatusLabel.stringValue = eventKit.hasCalendarAccess ? "Granted" : "Not Granted"
        calAccessStatusLabel.textColor = eventKit.hasCalendarAccess ? ProntoTheme.mint : ProntoTheme.amber

        remAccessStatusLabel.stringValue = eventKit.hasReminderAccess ? "Granted" : "Not Granted"
        remAccessStatusLabel.textColor = eventKit.hasReminderAccess ? ProntoTheme.mint : ProntoTheme.amber

        let cGranted = contacts.authorizationStatus == .authorized
        contactsAccessStatusLabel.stringValue = cGranted ? "Granted" : "Not Granted"
        contactsAccessStatusLabel.textColor = cGranted ? ProntoTheme.mint : ProntoTheme.amber
    }
}
