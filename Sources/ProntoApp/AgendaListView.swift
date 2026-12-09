import AppKit
import ProntoCore

@MainActor
final class AgendaListView: NSView {
    private let vm: PopoverViewModel

    private let dayLabel = NSTextField(labelWithString: "")
    private let dateLabel = NSTextField(labelWithString: "")
    private let tzPill = PillButton(title: "Local", symbolName: "globe", symbolSize: 10.5, horizontalPadding: 8, verticalPadding: 3)
    private let overdueBox = StyledBoxView()
    private let overdueLabel = NSTextField(labelWithString: "")
    private let scrollView = NSScrollView()
    private let listDocView = FlippedView()
    private let listStack = NSStackView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")

    override var isFlipped: Bool { true }

    init(vm: PopoverViewModel) {
        self.vm = vm
        super.init(frame: .zero)
        setupUI()
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI() {
        setContentHuggingPriority(.init(1), for: .vertical)
        setContentCompressionResistancePriority(.init(1), for: .vertical)

        let root = NSStackView()
        root.orientation = .vertical
        root.spacing = 8
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: topAnchor),
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        // Day Header + Time Zone Switcher Pill
        let headerRow = NSStackView()
        headerRow.orientation = .horizontal
        headerRow.spacing = 6
        headerRow.alignment = .centerY
        headerRow.edgeInsets = NSEdgeInsets(top: 0, left: 2, bottom: 0, right: 2)
        headerRow.setContentHuggingPriority(.required, for: .vertical)
        headerRow.setContentCompressionResistancePriority(.required, for: .vertical)

        tzPill.onClick = { [weak self] in
            self?.showTimeZoneMenu()
        }

        headerRow.addArrangedSubview(dayLabel)
        headerRow.addArrangedSubview(dateLabel)
        headerRow.addArrangedSubview(NSView())
        headerRow.addArrangedSubview(tzPill)
        root.addArrangedSubview(headerRow)
        headerRow.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // Overdue banner
        overdueBox.cornerRadius = 8
        overdueBox.borderWidth = 0
        overdueBox.fillColor = ProntoTheme.overdueRed.withAlphaComponent(0.13)
        overdueBox.isHidden = true
        overdueBox.setContentHuggingPriority(.required, for: .vertical)
        overdueBox.setContentCompressionResistancePriority(.required, for: .vertical)
        overdueBox.translatesAutoresizingMaskIntoConstraints = false

        overdueLabel.textColor = ProntoTheme.overdueRed
        overdueLabel.translatesAutoresizingMaskIntoConstraints = false
        overdueBox.addSubview(overdueLabel)
        NSLayoutConstraint.activate([
            overdueLabel.topAnchor.constraint(equalTo: overdueBox.topAnchor, constant: 5),
            overdueLabel.bottomAnchor.constraint(equalTo: overdueBox.bottomAnchor, constant: -5),
            overdueLabel.leadingAnchor.constraint(equalTo: overdueBox.leadingAnchor, constant: 9),
            overdueLabel.trailingAnchor.constraint(equalTo: overdueBox.trailingAnchor, constant: -9)
        ])
        root.addArrangedSubview(overdueBox)
        overdueBox.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // Scrollable list — flexes to fill all available vertical space
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.setContentHuggingPriority(.init(1), for: .vertical)
        scrollView.setContentCompressionResistancePriority(.init(1), for: .vertical)

        listDocView.translatesAutoresizingMaskIntoConstraints = false
        listStack.orientation = .vertical
        listStack.spacing = 6
        listStack.translatesAutoresizingMaskIntoConstraints = false
        listDocView.addSubview(listStack)

        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        listDocView.addSubview(emptyLabel)

        scrollView.documentView = listDocView
        root.addArrangedSubview(scrollView)
        scrollView.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        let minScrollHeight = scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 140)
        minScrollHeight.priority = .defaultHigh
        minScrollHeight.isActive = true

        NSLayoutConstraint.activate([
            listDocView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
            listStack.topAnchor.constraint(equalTo: listDocView.topAnchor, constant: 2),
            listStack.leadingAnchor.constraint(equalTo: listDocView.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: listDocView.trailingAnchor),
            listStack.bottomAnchor.constraint(equalTo: listDocView.bottomAnchor, constant: -4),

            emptyLabel.centerXAnchor.constraint(equalTo: listDocView.centerXAnchor),
            emptyLabel.topAnchor.constraint(equalTo: listDocView.topAnchor, constant: 28),
            emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: listDocView.leadingAnchor, constant: 16),
            emptyLabel.trailingAnchor.constraint(lessThanOrEqualTo: listDocView.trailingAnchor, constant: -16)
        ])
    }

    func refresh() {
        let scale = vm.settings.textSize.scale
        let cal = vm.activeCalendar

        if cal.isDateInToday(vm.selectedDate) { dayLabel.stringValue = "Today" }
        else if cal.isDateInTomorrow(vm.selectedDate) { dayLabel.stringValue = "Tomorrow" }
        else if cal.isDateInYesterday(vm.selectedDate) { dayLabel.stringValue = "Yesterday" }
        else {
            let df = DateFormatter()
            df.calendar = cal
            df.timeZone = cal.timeZone
            df.dateFormat = "EEEE"
            dayLabel.stringValue = df.string(from: vm.selectedDate)
        }
        dayLabel.font = .systemFont(ofSize: 14 * scale, weight: .bold)
        dayLabel.textColor = ProntoTheme.primaryText(self)

        let dfDate = DateFormatter()
        dfDate.calendar = cal
        dfDate.timeZone = cal.timeZone
        dfDate.dateFormat = "d MMM yyyy"
        dateLabel.stringValue = dfDate.string(from: vm.selectedDate)
        dateLabel.font = .systemFont(ofSize: 13 * scale)
        dateLabel.textColor = ProntoTheme.secondaryText(self)

        // Time Zone Switcher Pill
        tzPill.isHidden = !vm.settings.showTimeZoneSwitcher
        if vm.settings.showTimeZoneSwitcher {
            let city: String
            if let fav = vm.settings.favoriteTimeZones.first(where: { $0.identifier == vm.settings.selectedTimeZoneId }) {
                city = fav.cityName
            } else {
                city = TimeZone(identifier: vm.settings.selectedTimeZoneId)?
                    .identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? "Local"
            }
            tzPill.setTitle(city)
            tzPill.setFont(.systemFont(ofSize: 11 * scale, weight: .semibold))
            tzPill.fillColor = ProntoTheme.primaryText(self).withAlphaComponent(0.07)
            tzPill.hoverColor = ProntoTheme.primaryText(self).withAlphaComponent(0.12)
            tzPill.textColor = ProntoTheme.secondaryText(self)
        }

        // Overdue banner
        let overdueCount = vm.overdueRemindersOnToday.count
        overdueBox.isHidden = overdueCount == 0
        if overdueCount > 0 {
            overdueLabel.font = .systemFont(ofSize: 11 * scale, weight: .semibold)
            overdueLabel.stringValue = "● \(overdueCount) overdue reminder\(overdueCount == 1 ? "" : "s") pinned to today"
        }

        // Agenda rows
        listStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let items = vm.dayItems
        emptyLabel.isHidden = !items.isEmpty
        listStack.isHidden = items.isEmpty

        if items.isEmpty {
            emptyLabel.font = .systemFont(ofSize: 13 * scale, weight: .medium)
            emptyLabel.textColor = ProntoTheme.secondaryText(self)
            emptyLabel.stringValue = vm.settings.showEmptyDayQuotes
                ? EmptyDayQuotes.quote(for: vm.selectedDate, calendar: cal)
                : "Nothing scheduled"
        } else {
            for (idx, item) in items.enumerated() {
                let row = AgendaRowView(item: item, vm: vm, isHighlighted: vm.highlightedAgendaIndex == idx)
                listStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
            }
        }
    }

    private func showTimeZoneMenu() {
        let menu = NSMenu()
        for (idx, fav) in vm.settings.favoriteTimeZones.enumerated() {
            let mi = NSMenuItem(
                title: "\(fav.cityName) (\(CityTimeZones.formattedOffset(for: fav.identifier)))",
                action: #selector(timeZoneMenuPicked(_:)),
                keyEquivalent: ""
            )
            mi.target = self
            mi.tag = idx
            mi.state = (fav.identifier == vm.settings.selectedTimeZoneId) ? .on : .off
            menu.addItem(mi)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: tzPill.bounds.height + 4), in: tzPill)
    }

    @objc private func timeZoneMenuPicked(_ sender: NSMenuItem) {
        let favs = vm.settings.favoriteTimeZones
        guard sender.tag >= 0 && sender.tag < favs.count else { return }
        vm.settings.selectedTimeZoneId = favs[sender.tag].identifier
        Task {
            await vm.eventKit.refresh(anchorMonth: vm.displayedMonth)
            NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
        }
    }
}

@MainActor
private final class AgendaRowView: NSView, NSDraggingSource {
    private let item: CalendarItem
    private let vm: PopoverViewModel
    private let isHighlighted: Bool
    private let box = StyledBoxView()
    private var dragStartPoint: NSPoint?
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(item: CalendarItem, vm: PopoverViewModel, isHighlighted: Bool = false) {
        self.item = item
        self.vm = vm
        self.isHighlighted = isHighlighted
        super.init(frame: .zero)
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError() }

    private var isOverdue: Bool {
        item.isOverdue(relativeTo: Date(), calendar: vm.activeCalendar)
    }

    private var isStartingSoonOrNow: Bool {
        guard item.kind == .event && !item.isAllDay else { return false }
        let now = Date()
        let delta = item.startDate.timeIntervalSince(now)
        return (item.startDate <= now && item.endDate > now) || (delta >= 0 && delta <= 900)
    }

    private var timeLine: String {
        let cal = vm.activeCalendar
        if item.isAllDay {
            if item.isBirthday { return "Birthday" }
            if item.isSpecialDay { return item.specialDaySubtitle ?? "Special day" }
            return "All day"
        }
        let tf = DateFormatter()
        tf.calendar = cal
        tf.timeZone = cal.timeZone
        tf.dateFormat = "h:mm a"

        if item.kind == .reminder {
            if isOverdue {
                let df = DateFormatter()
                df.calendar = cal
                df.timeZone = cal.timeZone
                df.dateFormat = "d MMM, h:mm a"
                return "Overdue · \(df.string(from: item.startDate))"
            }
            return tf.string(from: item.startDate)
        }
        return "\(tf.string(from: item.startDate)) – \(tf.string(from: item.endDate))"
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        box.fillColor = ProntoTheme.cardHover(self)
    }

    override func mouseExited(with event: NSEvent) {
        box.fillColor = ProntoTheme.cardBackground(self)
    }

    private func setupUI() {
        let scale = vm.settings.textSize.scale
        translatesAutoresizingMaskIntoConstraints = false

        box.cornerRadius = 10
        box.borderWidth = isHighlighted ? 1.8 : (item.isInvitation ? 1.2 : 1)
        box.dashedBorder = item.isInvitation && !isHighlighted
        box.fillColor = isHighlighted ? ProntoTheme.cardHover(self) : ProntoTheme.cardBackground(self)
        box.borderColor = isHighlighted
            ? ProntoTheme.accent
            : (item.isInvitation
                ? NSColor(hex: item.calendarColorHex).withAlphaComponent(0.55)
                : ProntoTheme.subtleBorder(self))
        box.translatesAutoresizingMaskIntoConstraints = false
        addSubview(box)
        NSLayoutConstraint.activate([
            box.topAnchor.constraint(equalTo: topAnchor),
            box.leadingAnchor.constraint(equalTo: leadingAnchor),
            box.trailingAnchor.constraint(equalTo: trailingAnchor),
            box.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        let hStack = NSStackView()
        hStack.orientation = .horizontal
        hStack.alignment = .centerY
        hStack.spacing = 10
        hStack.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(hStack)
        NSLayoutConstraint.activate([
            hStack.topAnchor.constraint(equalTo: box.topAnchor, constant: 8),
            hStack.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -8),
            hStack.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
            hStack.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10)
        ])

        // Leading indicator
        if item.kind == .reminder {
            let checkColor = item.isCompleted
                ? ProntoTheme.mint
                : (isOverdue ? ProntoTheme.overdueRed : NSColor(hex: item.calendarColorHex))
            let checkbox = ReminderCheckboxView(
                isCompleted: item.isCompleted,
                tintColor: checkColor,
                scale: scale
            ) { [weak self] in
                self?.toggleReminder()
            }
            hStack.addArrangedSubview(checkbox)
        } else if item.isBirthday {
            let gift = NSImageView(image: NSImage(systemSymbolName: "gift.fill", accessibilityDescription: "Birthday")!)
            gift.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13 * scale, weight: .medium)
            gift.contentTintColor = ProntoTheme.accent
            gift.translatesAutoresizingMaskIntoConstraints = false
            gift.widthAnchor.constraint(equalToConstant: 16).isActive = true
            gift.heightAnchor.constraint(equalToConstant: 16).isActive = true
            hStack.addArrangedSubview(gift)
        } else {
            let bar = StyledBoxView()
            bar.cornerRadius = 2
            bar.borderWidth = 0
            bar.fillColor = NSColor(hex: item.calendarColorHex)
            bar.translatesAutoresizingMaskIntoConstraints = false
            bar.widthAnchor.constraint(equalToConstant: 3.5).isActive = true
            bar.heightAnchor.constraint(equalToConstant: 28 * scale).isActive = true
            hStack.addArrangedSubview(bar)
        }

        // Middle text stack
        let textStack = NSStackView()
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2.5

        let metaRow = NSStackView()
        metaRow.orientation = .horizontal
        metaRow.alignment = .centerY
        metaRow.spacing = 5

        let timeLbl = NSTextField(labelWithString: timeLine)
        timeLbl.font = .systemFont(ofSize: 11 * scale, weight: isOverdue ? .semibold : .regular)
        timeLbl.textColor = isOverdue ? ProntoTheme.overdueRed : ProntoTheme.secondaryText(self)
        metaRow.addArrangedSubview(timeLbl)

        if item.hasNotes { metaRow.addArrangedSubview(microIcon("text.alignleft", scale: scale)) }
        if item.isRecurring { metaRow.addArrangedSubview(microIcon("repeat", scale: scale)) }
        if item.hasAttachments { metaRow.addArrangedSubview(microIcon("paperclip", scale: scale)) }

        if item.isInvitation {
            let badge = PillButton(
                title: "Invitation",
                font: .systemFont(ofSize: 9.5 * scale, weight: .semibold),
                horizontalPadding: 6,
                verticalPadding: 1.5
            )
            badge.fillColor = ProntoTheme.sky.withAlphaComponent(0.14)
            badge.hoverColor = ProntoTheme.sky.withAlphaComponent(0.14)
            badge.textColor = ProntoTheme.sky
            metaRow.addArrangedSubview(badge)
        }
        textStack.addArrangedSubview(metaRow)

        let titleLbl = NSTextField(labelWithString: item.title)
        titleLbl.lineBreakMode = .byTruncatingTail
        if item.isCompleted {
            titleLbl.attributedStringValue = NSAttributedString(
                string: item.title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 13 * scale, weight: .semibold),
                    .foregroundColor: ProntoTheme.secondaryText(self),
                    .strikethroughStyle: NSUnderlineStyle.single.rawValue
                ]
            )
        } else {
            titleLbl.font = .systemFont(ofSize: 13 * scale, weight: .semibold)
            titleLbl.textColor = ProntoTheme.primaryText(self)
        }
        textStack.addArrangedSubview(titleLbl)

        if let org = item.organizerName, item.isInvitation {
            let orgLbl = NSTextField(labelWithString: org)
            orgLbl.font = .systemFont(ofSize: 11 * scale)
            orgLbl.textColor = ProntoTheme.secondaryText(self)
            textStack.addArrangedSubview(orgLbl)
        }

        hStack.addArrangedSubview(textStack)
        hStack.addArrangedSubview(NSView())

        // Trailing action: invitation pills OR Join pill
        if item.isInvitation {
            let ansStack = NSStackView()
            ansStack.orientation = .horizontal
            ansStack.spacing = 4
            ansStack.addArrangedSubview(makeInvitePill("checkmark", status: .accepted, color: ProntoTheme.mint, tooltip: "Accept"))
            ansStack.addArrangedSubview(makeInvitePill("questionmark", status: .tentative, color: ProntoTheme.amber, tooltip: "Maybe"))
            ansStack.addArrangedSubview(makeInvitePill("xmark", status: .declined, color: ProntoTheme.overdueRed, tooltip: "Decline"))
            hStack.addArrangedSubview(ansStack)
        } else if let meeting = item.meetingLink {
            let urgent = isStartingSoonOrNow
            let joinPill = PillButton(
                title: meeting.buttonTitle,
                symbolName: "video.fill",
                symbolSize: 9.5 * scale,
                font: .systemFont(ofSize: 11 * scale, weight: .semibold),
                horizontalPadding: 9,
                verticalPadding: 4
            )
            joinPill.fillColor = urgent ? ProntoTheme.sky : ProntoTheme.sky.withAlphaComponent(0.14)
            joinPill.hoverColor = urgent ? ProntoTheme.sky.withAlphaComponent(0.86) : ProntoTheme.sky.withAlphaComponent(0.22)
            joinPill.textColor = urgent ? .white : ProntoTheme.sky
            joinPill.onClick = { [weak self] in
                guard let self else { return }
                self.vm.joinMeeting(self.item)
            }
            hStack.addArrangedSubview(joinPill)
        }
    }

    private func microIcon(_ symbol: String, scale: CGFloat) -> NSView {
        let iv = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!)
        iv.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9.5 * scale, weight: .medium)
        iv.contentTintColor = ProntoTheme.secondaryText(self)
        return iv
    }

    private func makeInvitePill(_ symbol: String, status: InvitationStatus, color: NSColor, tooltip: String) -> NSView {
        let active = item.selfInvitationStatus == status
        let pill = PillButton(
            title: "",
            symbolName: symbol,
            symbolSize: 9.5 * vm.settings.textSize.scale,
            horizontalPadding: 6,
            verticalPadding: 6
        )
        pill.fillColor = active ? color : color.withAlphaComponent(0.14)
        pill.hoverColor = active ? color : color.withAlphaComponent(0.24)
        pill.textColor = active ? .white : color
        pill.toolTip = tooltip
        pill.onClick = { [weak self] in
            guard let self else { return }
            Task {
                await self.vm.eventKit.respondToInvitation(self.item, status: status)
                NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
            }
        }
        return pill
    }

    @objc private func toggleReminder() {
        Task {
            await vm.eventKit.toggleReminderCompleted(item)
            NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
        }
    }

    @objc private func joinClicked() {
        vm.joinMeeting(item)
    }

    override func mouseDown(with event: NSEvent) {
        dragStartPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard !item.isSpecialDay && !item.isBirthday, let start = dragStartPoint else { return }
        let cur = convert(event.locationInWindow, from: nil)
        if hypot(cur.x - start.x, cur.y - start.y) > 8 {
            dragStartPoint = nil
            let pbItem = NSPasteboardItem()
            pbItem.setString("\(item.id)|\(item.startDate.timeIntervalSince1970)", forType: .string)
            let session = beginDraggingSession(with: [NSDraggingItem(pasteboardWriter: pbItem)], event: event, source: self)
            session.animatesToStartingPositionsOnCancelOrFail = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard dragStartPoint != nil else { return }
        dragStartPoint = nil
        if item.isBirthday {
            showBirthdayMenu()
        } else {
            vm.openItem(item)
            NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
        }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        return .move
    }

    private func showBirthdayMenu() {
        let menu = NSMenu()
        let name = item.title.replacingOccurrences(of: "'s Birthday", with: "")
        let header = NSMenuItem(title: "Wish \(name) Happy Birthday", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())
        if item.birthdayPhone != nil {
            let msg = NSMenuItem(title: "Send Message", action: #selector(wishViaMessages), keyEquivalent: "")
            msg.target = self
            menu.addItem(msg)
        }
        if item.birthdayEmail != nil {
            let mail = NSMenuItem(title: "Send Email", action: #selector(wishViaEmail), keyEquivalent: "")
            mail.target = self
            menu.addItem(mail)
        }
        if item.birthdayPhone == nil && item.birthdayEmail == nil {
            let none = NSMenuItem(title: "No phone or email on contact", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        NSMenu.popUpContextMenu(menu, with: NSApp.currentEvent ?? NSEvent(), for: self)
    }

    @objc private func wishViaMessages() {
        vm.wishHappyBirthday(email: item.birthdayEmail, phone: item.birthdayPhone, viaMessages: true)
    }

    @objc private func wishViaEmail() {
        vm.wishHappyBirthday(email: item.birthdayEmail, phone: item.birthdayPhone, viaMessages: false)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        if let meeting = item.meetingLink {
            let joinItem = NSMenuItem(title: meeting.buttonTitle, action: #selector(joinClicked), keyEquivalent: "")
            joinItem.target = self
            menu.addItem(joinItem)
        }
        if item.kind == .reminder {
            let done = NSMenuItem(
                title: item.isCompleted ? "Mark as Not Completed" : "Mark as Completed",
                action: #selector(toggleReminder),
                keyEquivalent: ""
            )
            done.target = self
            menu.addItem(done)

            let snoozeMenu = NSMenu()
            for (idx, opt) in SnoozeOption.allCases.enumerated() {
                let sItem = NSMenuItem(title: opt.rawValue, action: #selector(snoozePicked(_:)), keyEquivalent: "")
                sItem.tag = idx
                sItem.target = self
                snoozeMenu.addItem(sItem)
            }
            let snoozeRoot = NSMenuItem(title: "Snooze", action: nil, keyEquivalent: "")
            snoozeRoot.submenu = snoozeMenu
            menu.addItem(snoozeRoot)
        }
        if !item.isSpecialDay && !item.isBirthday {
            let edit = NSMenuItem(title: "Edit", action: #selector(editClicked), keyEquivalent: "")
            edit.target = self
            menu.addItem(edit)

            let dup = NSMenuItem(
                title: item.kind == .event ? "Duplicate as Reminder" : "Duplicate as Event",
                action: #selector(duplicateClicked),
                keyEquivalent: ""
            )
            dup.target = self
            menu.addItem(dup)
        }
        if let loc = item.location, !loc.isEmpty {
            let maps = NSMenuItem(title: "Open in Maps", action: #selector(openMapsClicked), keyEquivalent: "")
            maps.target = self
            menu.addItem(maps)
        }
        let openApp = NSMenuItem(
            title: item.kind == .reminder ? "Open in Reminders" : "Open in Calendar",
            action: #selector(openSystemAppClicked),
            keyEquivalent: ""
        )
        openApp.target = self
        menu.addItem(openApp)

        if !item.isSpecialDay && !item.isBirthday {
            menu.addItem(.separator())
            let del = NSMenuItem(title: "Delete", action: #selector(deleteClicked), keyEquivalent: "")
            del.target = self
            menu.addItem(del)
        }
        return menu
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? {
        var parts = [item.title, timeLine, item.calendarTitle]
        if item.isRecurring { parts.append("Repeating") }
        if item.kind == .reminder { parts.append(item.isCompleted ? "Completed" : "Incomplete reminder") }
        return parts.joined(separator: ", ")
    }
    override func accessibilityPerformPress() -> Bool {
        if item.isBirthday {
            showBirthdayMenu()
        } else {
            vm.openItem(item)
            NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
        }
        return true
    }

    @objc private func snoozePicked(_ sender: NSMenuItem) {
        let all = SnoozeOption.allCases
        guard sender.tag >= 0 && sender.tag < all.count else { return }
        let opt = all[sender.tag]
        Task {
            await vm.eventKit.snoozeReminder(item, option: opt)
            NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
        }
    }

    @objc private func editClicked() {
        vm.openItem(item)
        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
    }

    @objc private func duplicateClicked() {
        Task {
            await vm.eventKit.duplicateAsOppositeKind(item)
            NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
        }
    }

    @objc private func openMapsClicked() {
        if let loc = item.location { vm.openInMaps(address: loc) }
    }

    @objc private func openSystemAppClicked() {
        if item.kind == .reminder { vm.openRemindersApp() } else { vm.openCalendarApp() }
    }

    @objc private func deleteClicked() {
        vm.requestDelete(item)
        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
    }
}

private final class ReminderCheckboxView: NSView {
    private let isCompleted: Bool
    private let tintColor: NSColor
    private let scale: CGFloat
    private let onToggle: () -> Void
    private var isHovered = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(isCompleted: Bool, tintColor: NSColor, scale: CGFloat, onToggle: @escaping () -> Void) {
        self.isCompleted = isCompleted
        self.tintColor = tintColor
        self.scale = scale
        self.onToggle = onToggle
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let hitSize = ceil(24 * scale)
        widthAnchor.constraint(equalToConstant: hitSize).isActive = true
        heightAnchor.constraint(equalToConstant: hitSize).isActive = true
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        toolTip = isCompleted ? "Mark as Not Completed" : "Mark as Completed"
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) {
            onToggle()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = 8.5 * scale
        let circleRect = NSRect(
            x: bounds.midX - r,
            y: bounds.midY - r,
            width: r * 2,
            height: r * 2
        )

        if isHovered {
            tintColor.withAlphaComponent(0.14).setFill()
            NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)).fill()
        }

        if isCompleted {
            tintColor.setFill()
            NSBezierPath(ovalIn: circleRect).fill()

            let check = NSBezierPath()
            check.move(to: NSPoint(x: circleRect.minX + circleRect.width * 0.27, y: circleRect.midY + 0.5))
            check.line(to: NSPoint(x: circleRect.minX + circleRect.width * 0.44, y: circleRect.minY + circleRect.height * 0.68))
            check.line(to: NSPoint(x: circleRect.minX + circleRect.width * 0.74, y: circleRect.minY + circleRect.height * 0.34))
            NSColor.white.setStroke()
            check.lineWidth = 1.8 * scale
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            check.stroke()
        } else {
            let ring = NSBezierPath(ovalIn: circleRect.insetBy(dx: 0.9, dy: 0.9))
            tintColor.setStroke()
            ring.lineWidth = 1.6 * scale
            ring.stroke()
        }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }
    override func accessibilityLabel() -> String? { isCompleted ? "Completed reminder" : "Incomplete reminder" }
    override func accessibilityValue() -> Any? { NSNumber(value: isCompleted) }
    override func accessibilityPerformPress() -> Bool {
        onToggle()
        return true
    }
}
