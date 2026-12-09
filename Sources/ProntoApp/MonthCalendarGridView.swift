import AppKit
import ProntoCore

@MainActor
final class MonthCalendarGridView: NSView {
    private let vm: PopoverViewModel

    private let monthTitleButton = NSButton()
    private let jumpButton = NSButton()
    private let prevButton = MonthDropArrowButton()
    private let nextButton = MonthDropArrowButton()
    private let weekdayStack = NSStackView()
    private let gridStack = NSStackView()
    private var dayCells: [MonthDayCellView] = []
    private var jumpPopover: NSPopover?

    override var isFlipped: Bool { true }

    init(vm: PopoverViewModel) {
        self.vm = vm
        super.init(frame: .zero)
        setupUI()
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI() {
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)

        let root = NSStackView()
        root.orientation = .vertical
        root.spacing = 6
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: topAnchor),
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        // Header row
        let headerRow = NSStackView()
        headerRow.orientation = .horizontal
        headerRow.spacing = 4
        headerRow.alignment = .centerY
        headerRow.edgeInsets = NSEdgeInsets(top: 0, left: 2, bottom: 2, right: 2)

        monthTitleButton.isBordered = false
        monthTitleButton.target = self
        monthTitleButton.action = #selector(todayClicked)
        monthTitleButton.toolTip = "Click for today"

        jumpButton.isBordered = false
        jumpButton.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Jump to date")
        jumpButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        jumpButton.target = self
        jumpButton.action = #selector(jumpClicked)
        jumpButton.toolTip = "Jump to any month or date"

        prevButton.isBordered = false
        prevButton.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Previous month")
        prevButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)
        prevButton.target = self
        prevButton.action = #selector(prevClicked)
        prevButton.translatesAutoresizingMaskIntoConstraints = false
        prevButton.widthAnchor.constraint(equalToConstant: 24).isActive = true
        prevButton.heightAnchor.constraint(equalToConstant: 24).isActive = true
        prevButton.onDragHover = { [weak self] in self?.vm.shiftMonth(by: -1) }

        nextButton.isBordered = false
        nextButton.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Next month")
        nextButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)
        nextButton.target = self
        nextButton.action = #selector(nextClicked)
        nextButton.translatesAutoresizingMaskIntoConstraints = false
        nextButton.widthAnchor.constraint(equalToConstant: 24).isActive = true
        nextButton.heightAnchor.constraint(equalToConstant: 24).isActive = true
        nextButton.onDragHover = { [weak self] in self?.vm.shiftMonth(by: 1) }

        headerRow.addArrangedSubview(monthTitleButton)
        headerRow.addArrangedSubview(jumpButton)
        headerRow.addArrangedSubview(NSView())
        headerRow.addArrangedSubview(prevButton)
        headerRow.addArrangedSubview(nextButton)
        root.addArrangedSubview(headerRow)
        headerRow.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // Weekday labels
        weekdayStack.orientation = .horizontal
        weekdayStack.distribution = .fillEqually
        weekdayStack.spacing = 2
        for wd in ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"] {
            let lbl = NSTextField(labelWithString: wd)
            lbl.alignment = .center
            weekdayStack.addArrangedSubview(lbl)
        }
        root.addArrangedSubview(weekdayStack)
        weekdayStack.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // 6x7 day cells
        gridStack.orientation = .vertical
        gridStack.spacing = 2
        for _ in 0..<6 {
            let row = NSStackView()
            row.orientation = .horizontal
            row.distribution = .fillEqually
            row.spacing = 2
            for _ in 0..<7 {
                let cell = MonthDayCellView()
                cell.onSelectDay = { [weak self] date in
                    guard let self else { return }
                    self.vm.selectedDate = date
                    if !self.vm.activeCalendar.isDate(date, equalTo: self.vm.displayedMonth, toGranularity: .month) {
                        self.vm.displayedMonth = date
                        Task { await self.vm.eventKit.refresh(anchorMonth: date) }
                    }
                    NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
                }
                cell.onDropItemId = { [weak self] payload, day in
                    guard let self else { return }
                    let parts = payload.split(separator: "|", maxSplits: 1).map(String.init)
                    let itemId = parts[0]
                    let targetTs = parts.count > 1 ? TimeInterval(parts[1]) : nil
                    let match: CalendarItem?
                    if let targetTs {
                        match = self.vm.eventKit.allItems.first(where: {
                            $0.id == itemId && abs($0.startDate.timeIntervalSince1970 - targetTs) < 2.0
                        }) ?? self.vm.eventKit.allItems.first(where: { $0.id == itemId })
                    } else {
                        match = self.vm.eventKit.allItems.first(where: { $0.id == itemId })
                    }
                    if let item = match {
                        self.vm.requestMove(item, toDay: day)
                    }
                }
                dayCells.append(cell)
                row.addArrangedSubview(cell)
            }
            gridStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: gridStack.widthAnchor).isActive = true
        }
        root.addArrangedSubview(gridStack)
        gridStack.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
    }

    func refresh() {
        let scale = vm.settings.textSize.scale
        var cal = vm.activeCalendar
        cal.firstWeekday = 2

        let dfMonth = DateFormatter()
        dfMonth.calendar = cal
        dfMonth.timeZone = cal.timeZone
        dfMonth.dateFormat = "MMMM"
        let dfYear = DateFormatter()
        dfYear.calendar = cal
        dfYear.timeZone = cal.timeZone
        dfYear.dateFormat = "yyyy"

        let attrTitle = NSMutableAttributedString(
            string: dfMonth.string(from: vm.displayedMonth) + " ",
            attributes: [
                .font: NSFont.systemFont(ofSize: 16 * scale, weight: .bold),
                .foregroundColor: ProntoTheme.primaryText(self)
            ]
        )
        attrTitle.append(NSAttributedString(
            string: dfYear.string(from: vm.displayedMonth),
            attributes: [
                .font: NSFont.systemFont(ofSize: 16 * scale, weight: .regular),
                .foregroundColor: ProntoTheme.secondaryText(self)
            ]
        ))
        monthTitleButton.attributedTitle = attrTitle
        jumpButton.contentTintColor = ProntoTheme.secondaryText(self)
        prevButton.contentTintColor = ProntoTheme.secondaryText(self)
        nextButton.contentTintColor = ProntoTheme.secondaryText(self)

        for case let lbl as NSTextField in weekdayStack.arrangedSubviews {
            lbl.font = .systemFont(ofSize: 10.5 * scale, weight: .semibold)
            lbl.textColor = ProntoTheme.secondaryText(self)
        }

        guard let monthInterval = cal.dateInterval(of: .month, for: vm.displayedMonth),
              let firstWeek = cal.dateInterval(of: .weekOfMonth, for: monthInterval.start) else {
            return
        }

        var cursor = firstWeek.start
        for cell in dayCells {
            let inMonth = cal.isDate(cursor, equalTo: vm.displayedMonth, toGranularity: .month)
            let isToday = cal.isDateInToday(cursor)
            let isSelected = cal.isDate(cursor, inSameDayAs: vm.selectedDate)
            let dots = vm.eventKit.dotColors(on: cursor).map { NSColor(hex: $0) }
            let dayNum = cal.component(.day, from: cursor)

            cell.configure(
                date: cursor,
                dayNumber: dayNum,
                inDisplayedMonth: inMonth,
                isToday: isToday,
                isSelected: isSelected,
                dots: dots,
                scale: scale
            )
            cursor = cal.date(byAdding: .day, value: 1, to: cursor) ?? cursor.addingTimeInterval(86400)
        }
    }

    @objc private func todayClicked() {
        vm.goToToday()
        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
    }

    @objc private func prevClicked() {
        vm.shiftMonth(by: -1)
        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
    }

    @objc private func nextClicked() {
        vm.shiftMonth(by: 1)
        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
    }

    @objc private func jumpClicked() {
        if let pop = jumpPopover, pop.isShown {
            pop.performClose(nil)
            return
        }
        let pop = NSPopover()
        pop.behavior = .transient
        let vc = JumpToDateViewController(initialDate: vm.selectedDate, calendar: vm.activeCalendar) { [weak self] chosen in
            pop.performClose(nil)
            self?.vm.jumpToDate(chosen)
            NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
        }
        pop.contentViewController = vc
        pop.show(relativeTo: jumpButton.bounds, of: jumpButton, preferredEdge: .maxY)
        jumpPopover = pop
    }
}

private final class MonthDropArrowButton: NSButton {
    var onDragHover: (() -> Void)?
    private var lastTrigger: Date = .distantPast

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.string])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let now = Date()
        if now.timeIntervalSince(lastTrigger) > 0.7 {
            lastTrigger = now
            onDragHover?()
            NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
        }
        return .move
    }
}

private final class MonthDayCellView: NSView {
    var onSelectDay: ((Date) -> Void)?
    var onDropItemId: ((String, Date) -> Void)?

    private var date: Date = Date()
    private var dayNumber: Int = 1
    private var inDisplayedMonth: Bool = true
    private var isToday: Bool = false
    private var isSelected: Bool = false
    private var dots: [NSColor] = []
    private var scale: CGFloat = 1.0
    private var isDropTarget: Bool = false
    private var isHovered: Bool = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?
    private var heightConstraint: NSLayoutConstraint!

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.string])
        translatesAutoresizingMaskIntoConstraints = false
        heightConstraint = heightAnchor.constraint(equalToConstant: 33)
        heightConstraint.isActive = true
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

    func configure(
        date: Date,
        dayNumber: Int,
        inDisplayedMonth: Bool,
        isToday: Bool,
        isSelected: Bool,
        dots: [NSColor],
        scale: CGFloat
    ) {
        self.date = date
        self.dayNumber = dayNumber
        self.inDisplayedMonth = inDisplayedMonth
        self.isToday = isToday
        self.isSelected = isSelected
        self.dots = dots
        self.scale = scale
        heightConstraint.constant = 32 * scale
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onSelectDay?(date)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isDropTarget = true
        needsDisplay = true
        return .move
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDropTarget = false
        needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDropTarget = false
        needsDisplay = true
        if let str = sender.draggingPasteboard.string(forType: .string) {
            onDropItemId?(str, date)
            return true
        }
        return false
    }

    override func draw(_ dirtyRect: NSRect) {
        // Flipped coordinates: top-down! Day number pill at top, dots cleanly below it
        let pillW = 26 * scale
        let pillH = 22 * scale
        let pillRect = NSRect(
            x: (bounds.width - pillW) * 0.5,
            y: 1.5,
            width: pillW,
            height: pillH
        )
        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 7, yRadius: 7)

        if isSelected {
            (isToday ? ProntoTheme.accent : ProntoTheme.primaryText(self).withAlphaComponent(ProntoTheme.isDark(self) ? 0.30 : 0.86)).setFill()
            pillPath.fill()
        } else if isToday {
            ProntoTheme.accent.withAlphaComponent(0.10).setFill()
            pillPath.fill()
            ProntoTheme.accent.setStroke()
            pillPath.lineWidth = 1.4
            pillPath.stroke()
        } else if isHovered {
            ProntoTheme.primaryText(self).withAlphaComponent(0.06).setFill()
            pillPath.fill()
        }

        if isDropTarget {
            let outer = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7)
            ProntoTheme.accent.setStroke()
            outer.lineWidth = 1.5
            outer.stroke()
        }

        let textColor: NSColor
        if isSelected {
            textColor = .white
        } else if isToday {
            textColor = ProntoTheme.accent
        } else if inDisplayedMonth {
            textColor = ProntoTheme.primaryText(self)
        } else {
            textColor = ProntoTheme.secondaryText(self).withAlphaComponent(0.42)
        }

        let str = NSAttributedString(
            string: "\(dayNumber)",
            attributes: [
                .font: NSFont.systemFont(ofSize: 12 * scale, weight: (isToday || isSelected) ? .bold : .medium),
                .foregroundColor: textColor
            ]
        )
        let sz = str.size()
        str.draw(at: NSPoint(x: pillRect.midX - sz.width * 0.5, y: pillRect.midY - sz.height * 0.5))

        // Colored calendar dots centered beneath the day pill
        if !dots.isEmpty {
            let dotSize: CGFloat = 3.8
            let spacing: CGFloat = 2.5
            let totalW = CGFloat(dots.count) * dotSize + CGFloat(max(0, dots.count - 1)) * spacing
            var x = bounds.midX - totalW * 0.5
            let y = pillRect.maxY + 2.8
            for color in dots {
                color.setFill()
                NSBezierPath(ovalIn: NSRect(x: x, y: y, width: dotSize, height: dotSize)).fill()
                x += dotSize + spacing
            }
        }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? {
        let df = DateFormatter()
        df.dateStyle = .full
        df.timeStyle = .none
        var parts = [df.string(from: date)]
        if isToday { parts.append("Today") }
        if isSelected { parts.append("Selected") }
        if !dots.isEmpty { parts.append("\(dots.count) calendar source\(dots.count == 1 ? "" : "s")") }
        return parts.joined(separator: ", ")
    }
    override func accessibilityPerformPress() -> Bool {
        onSelectDay?(date)
        return true
    }
}

@MainActor
private final class JumpToDateViewController: NSViewController {
    private var year: Int
    private let calendar: Calendar
    private let onPick: (Date) -> Void
    private let yearLabel = NSTextField(labelWithString: "")
    private let datePicker = NSDatePicker()

    init(initialDate: Date, calendar: Calendar, onPick: @escaping (Date) -> Void) {
        self.year = calendar.component(.year, from: initialDate)
        self.calendar = calendar
        self.onPick = onPick
        super.init(nibName: nil, bundle: nil)
        datePicker.dateValue = initialDate
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = FlippedView(frame: NSRect(x: 0, y: 0, width: 256, height: 228))
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12)
        ])

        let yearBar = NSStackView()
        yearBar.orientation = .horizontal
        let prev = NSButton(title: "", target: self, action: #selector(prevYear))
        prev.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Previous year")
        prev.isBordered = false
        yearLabel.stringValue = "\(year)"
        yearLabel.font = .systemFont(ofSize: 14, weight: .bold)
        yearLabel.alignment = .center
        let next = NSButton(title: "", target: self, action: #selector(nextYear))
        next.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Next year")
        next.isBordered = false
        yearBar.addArrangedSubview(prev)
        yearBar.addArrangedSubview(NSView())
        yearBar.addArrangedSubview(yearLabel)
        yearBar.addArrangedSubview(NSView())
        yearBar.addArrangedSubview(next)
        stack.addArrangedSubview(yearBar)
        yearBar.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let months = Calendar.current.shortMonthSymbols
        for rowIdx in 0..<3 {
            let row = NSStackView()
            row.orientation = .horizontal
            row.distribution = .fillEqually
            row.spacing = 5
            for colIdx in 0..<4 {
                let mIdx = rowIdx * 4 + colIdx
                let btn = NSButton(title: months[mIdx], target: self, action: #selector(pickMonth(_:)))
                btn.tag = mIdx + 1
                btn.bezelStyle = .rounded
                btn.controlSize = .small
                row.addArrangedSubview(btn)
            }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        let sep = HairlineDivider()
        stack.addArrangedSubview(sep)
        sep.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let dateRow = NSStackView()
        dateRow.orientation = .horizontal
        datePicker.datePickerElements = .yearMonthDay
        datePicker.datePickerStyle = .textFieldAndStepper
        let goBtn = NSButton(title: "Go", target: self, action: #selector(goExactDate))
        goBtn.bezelStyle = .rounded
        goBtn.keyEquivalent = "\r"
        dateRow.addArrangedSubview(datePicker)
        dateRow.addArrangedSubview(NSView())
        dateRow.addArrangedSubview(goBtn)
        stack.addArrangedSubview(dateRow)
        dateRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        self.view = root
    }

    @objc private func prevYear() { year -= 1; yearLabel.stringValue = "\(year)" }
    @objc private func nextYear() { year += 1; yearLabel.stringValue = "\(year)" }

    @objc private func pickMonth(_ sender: NSButton) {
        if let d = calendar.date(from: DateComponents(year: year, month: sender.tag, day: 1)) {
            onPick(d)
        }
    }

    @objc private func goExactDate() {
        onPick(datePicker.dateValue)
    }
}

extension Notification.Name {
    static let prontoNeedsRefresh = Notification.Name("ProntoNeedsRefresh")
}
