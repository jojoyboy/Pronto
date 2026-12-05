import AppKit
import ProntoCore

@MainActor
final class ItemDetailView: NSView {
    private let vm: PopoverViewModel
    private var currentItem: CalendarItem?

    private let scrollView = NSScrollView()
    private let docView = FlippedView()
    private let stack = NSStackView()
    private let titleField = NSTextField()
    private let locationField = NSTextField()
    private let notesView = NSTextView()
    private let metaStack = NSStackView()
    private let docsStack = NSStackView()

    override var isFlipped: Bool { true }

    init(vm: PopoverViewModel) {
        self.vm = vm
        super.init(frame: .zero)
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI() {
        setContentHuggingPriority(.init(1), for: .vertical)
        setContentCompressionResistancePriority(.init(1), for: .vertical)

        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        docView.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(stack)
        scrollView.documentView = docView

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            docView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
            stack.topAnchor.constraint(equalTo: docView.topAnchor, constant: 4),
            stack.leadingAnchor.constraint(equalTo: docView.leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: docView.trailingAnchor, constant: -2),
            stack.bottomAnchor.constraint(equalTo: docView.bottomAnchor, constant: -8)
        ])
    }

    func refresh(with item: CalendarItem) {
        currentItem = item
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let scale = vm.settings.textSize.scale

        // Top Bar: < Back pill + calendar dot & title
        let topBar = NSStackView()
        topBar.orientation = .horizontal
        topBar.alignment = .centerY

        let backPill = PillButton(
            title: "Back",
            symbolName: "chevron.left",
            symbolSize: 10.5 * scale,
            font: .systemFont(ofSize: 12 * scale, weight: .semibold),
            horizontalPadding: 8,
            verticalPadding: 4
        )
        backPill.fillColor = ProntoTheme.accent.withAlphaComponent(0.12)
        backPill.hoverColor = ProntoTheme.accent.withAlphaComponent(0.20)
        backPill.textColor = ProntoTheme.accent
        backPill.onClick = { [weak self] in
            self?.vm.closeItemDetail()
            NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
        }

        let calDot = StyledBoxView()
        calDot.cornerRadius = 4
        calDot.borderWidth = 0
        calDot.fillColor = NSColor(hex: item.calendarColorHex)
        calDot.translatesAutoresizingMaskIntoConstraints = false
        calDot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        calDot.heightAnchor.constraint(equalToConstant: 8).isActive = true

        let calLbl = NSTextField(labelWithString: item.calendarTitle)
        calLbl.font = .systemFont(ofSize: 12 * scale, weight: .medium)
        calLbl.textColor = ProntoTheme.secondaryText(self)

        topBar.addArrangedSubview(backPill)
        topBar.addArrangedSubview(NSView())
        topBar.addArrangedSubview(calDot)
        topBar.addArrangedSubview(calLbl)
        stack.addArrangedSubview(topBar)
        topBar.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // Editable Title
        titleField.stringValue = item.title
        titleField.isBordered = false
        titleField.drawsBackground = false
        titleField.isEditable = !item.isSpecialDay
        titleField.font = .systemFont(ofSize: 16 * scale, weight: .bold)
        titleField.textColor = ProntoTheme.primaryText(self)
        stack.addArrangedSubview(titleField)
        titleField.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // Metadata Card
        let metaCard = StyledBoxView()
        metaCard.cornerRadius = 10
        metaCard.borderWidth = 1
        metaCard.fillColor = ProntoTheme.cardBackground(self)
        metaCard.borderColor = ProntoTheme.subtleBorder(self)

        metaStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        metaStack.orientation = .vertical
        metaStack.alignment = .leading
        metaStack.spacing = 6
        metaStack.translatesAutoresizingMaskIntoConstraints = false
        metaCard.addSubview(metaStack)
        NSLayoutConstraint.activate([
            metaStack.topAnchor.constraint(equalTo: metaCard.topAnchor, constant: 10),
            metaStack.leadingAnchor.constraint(equalTo: metaCard.leadingAnchor, constant: 10),
            metaStack.trailingAnchor.constraint(equalTo: metaCard.trailingAnchor, constant: -10),
            metaStack.bottomAnchor.constraint(equalTo: metaCard.bottomAnchor, constant: -10)
        ])

        let df = DateFormatter()
        df.calendar = vm.activeCalendar
        df.timeZone = item.timeZoneIdentifier.flatMap { TimeZone(identifier: $0) } ?? vm.activeCalendar.timeZone
        df.dateFormat = item.isAllDay ? "EEE d MMM yyyy" : "EEE d MMM, h:mm a"

        metaStack.addArrangedSubview(makeMetaRow("starts:", df.string(from: item.startDate), scale: scale))
        if item.kind == .event {
            metaStack.addArrangedSubview(makeMetaRow("ends:", df.string(from: item.endDate), scale: scale))
        }
        if let rec = item.recurrenceDescription {
            metaStack.addArrangedSubview(makeMetaRow("repeat:", rec, scale: scale))
        }
        if let tzId = item.timeZoneIdentifier, tzId != TimeZone.current.identifier {
            let localDF = DateFormatter()
            localDF.dateFormat = "h:mm a"
            metaStack.addArrangedSubview(makeMetaRow("zone:", "\(tzId) (\(localDF.string(from: item.startDate)) local)", scale: scale))
        }
        stack.addArrangedSubview(metaCard)
        metaCard.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // Join Meeting Pill
        if let meeting = item.meetingLink {
            let joinPill = PillButton(
                title: "\(meeting.buttonTitle)  (⌘J)",
                symbolName: "video.fill",
                symbolSize: 11 * scale,
                font: .systemFont(ofSize: 12.5 * scale, weight: .semibold),
                horizontalPadding: 12,
                verticalPadding: 7
            )
            joinPill.fillColor = ProntoTheme.sky
            joinPill.hoverColor = ProntoTheme.sky.withAlphaComponent(0.86)
            joinPill.textColor = .white
            joinPill.cornerRadius = 9
            joinPill.onClick = { [weak self] in
                if let item = self?.currentItem { self?.vm.joinMeeting(item) }
            }
            stack.addArrangedSubview(joinPill)
        }

        // Invitation Answer Pills
        if item.isInvitation {
            let invRow = NSStackView()
            invRow.orientation = .horizontal
            invRow.alignment = .centerY
            invRow.spacing = 6
            let lbl = NSTextField(labelWithString: "Respond:")
            lbl.font = .systemFont(ofSize: 11.5 * scale)
            lbl.textColor = ProntoTheme.secondaryText(self)
            invRow.addArrangedSubview(lbl)
            let specs: [(String, InvitationStatus, NSColor)] = [
                ("Accept", .accepted, ProntoTheme.mint),
                ("Maybe", .tentative, ProntoTheme.amber),
                ("Decline", .declined, ProntoTheme.overdueRed)
            ]
            for (title, status, tint) in specs {
                let active = item.selfInvitationStatus == status
                let pill = PillButton(
                    title: title,
                    font: .systemFont(ofSize: 11.5 * scale, weight: .semibold),
                    horizontalPadding: 9,
                    verticalPadding: 4
                )
                pill.fillColor = active ? tint : tint.withAlphaComponent(0.14)
                pill.hoverColor = active ? tint : tint.withAlphaComponent(0.24)
                pill.textColor = active ? .white : tint
                pill.onClick = { [weak self] in
                    guard let self else { return }
                    Task {
                        await self.vm.eventKit.respondToInvitation(item, status: status)
                        if let updated = self.vm.eventKit.allItems.first(where: { $0.id == item.id }) {
                            self.vm.selectedItem = updated
                        }
                        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
                    }
                }
                invRow.addArrangedSubview(pill)
            }
            stack.addArrangedSubview(invRow)
        }

        // Reminder Snooze Bar
        if item.kind == .reminder {
            let snoozeRow = NSStackView()
            snoozeRow.orientation = .horizontal
            snoozeRow.spacing = 5
            for opt in SnoozeOption.allCases {
                let pill = PillButton(
                    title: opt.rawValue,
                    font: .systemFont(ofSize: 11 * scale, weight: .medium),
                    horizontalPadding: 8,
                    verticalPadding: 4
                )
                pill.fillColor = ProntoTheme.primaryText(self).withAlphaComponent(0.07)
                pill.hoverColor = ProntoTheme.primaryText(self).withAlphaComponent(0.13)
                pill.textColor = ProntoTheme.primaryText(self)
                pill.onClick = { [weak self] in
                    guard let self else { return }
                    Task {
                        await self.vm.eventKit.snoozeReminder(item, option: opt)
                        self.vm.closeItemDetail()
                        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
                    }
                }
                snoozeRow.addArrangedSubview(pill)
            }
            stack.addArrangedSubview(snoozeRow)
        }

        if !item.isSpecialDay {
            // Where + Open in Maps
            let whereHeader = NSStackView()
            whereHeader.orientation = .horizontal
            whereHeader.alignment = .centerY
            let wLbl = NSTextField(labelWithString: "where")
            wLbl.font = .systemFont(ofSize: 11 * scale, weight: .semibold)
            wLbl.textColor = ProntoTheme.secondaryText(self)

            let mapsPill = PillButton(
                title: "Open in Maps",
                symbolName: "map",
                symbolSize: 10 * scale,
                font: .systemFont(ofSize: 11 * scale, weight: .semibold),
                horizontalPadding: 7,
                verticalPadding: 2.5
            )
            mapsPill.fillColor = ProntoTheme.sky.withAlphaComponent(0.12)
            mapsPill.hoverColor = ProntoTheme.sky.withAlphaComponent(0.20)
            mapsPill.textColor = ProntoTheme.sky
            mapsPill.onClick = { [weak self] in
                guard let self else { return }
                let loc = self.locationField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if !loc.isEmpty { self.vm.openInMaps(address: loc) }
            }

            whereHeader.addArrangedSubview(wLbl)
            whereHeader.addArrangedSubview(NSView())
            whereHeader.addArrangedSubview(mapsPill)
            stack.addArrangedSubview(whereHeader)
            whereHeader.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            locationField.stringValue = item.location ?? ""
            locationField.placeholderString = "Add a place or meeting link"
            locationField.bezelStyle = .roundedBezel
            locationField.font = .systemFont(ofSize: 12 * scale)
            stack.addArrangedSubview(locationField)
            locationField.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            // Notes
            let notesHeader = NSTextField(labelWithString: "notes")
            notesHeader.font = .systemFont(ofSize: 11 * scale, weight: .semibold)
            notesHeader.textColor = ProntoTheme.secondaryText(self)
            stack.addArrangedSubview(notesHeader)

            let notesBox = StyledBoxView()
            notesBox.cornerRadius = 8
            notesBox.borderWidth = 1
            notesBox.fillColor = ProntoTheme.cardBackground(self)
            notesBox.borderColor = ProntoTheme.subtleBorder(self)
            notesBox.translatesAutoresizingMaskIntoConstraints = false

            let notesScroll = NSScrollView()
            notesScroll.hasVerticalScroller = true
            notesScroll.drawsBackground = false
            notesScroll.borderType = .noBorder
            notesScroll.translatesAutoresizingMaskIntoConstraints = false

            notesView.string = item.notes ?? ""
            notesView.drawsBackground = false
            notesView.isRichText = false
            notesView.font = .systemFont(ofSize: 12 * scale)
            notesView.textColor = ProntoTheme.primaryText(self)
            notesScroll.documentView = notesView
            notesBox.addSubview(notesScroll)
            NSLayoutConstraint.activate([
                notesBox.heightAnchor.constraint(equalToConstant: 80),
                notesScroll.topAnchor.constraint(equalTo: notesBox.topAnchor, constant: 5),
                notesScroll.leadingAnchor.constraint(equalTo: notesBox.leadingAnchor, constant: 6),
                notesScroll.trailingAnchor.constraint(equalTo: notesBox.trailingAnchor, constant: -6),
                notesScroll.bottomAnchor.constraint(equalTo: notesBox.bottomAnchor, constant: -5)
            ])
            stack.addArrangedSubview(notesBox)
            notesBox.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            // Docs / Attachments
            let docsHeader = NSStackView()
            docsHeader.orientation = .horizontal
            docsHeader.alignment = .centerY
            let dLbl = NSTextField(labelWithString: "docs")
            dLbl.font = .systemFont(ofSize: 11 * scale, weight: .semibold)
            dLbl.textColor = ProntoTheme.secondaryText(self)

            let attachPill = PillButton(
                title: "Attach File…",
                symbolName: "paperclip",
                symbolSize: 10 * scale,
                font: .systemFont(ofSize: 11 * scale, weight: .semibold),
                horizontalPadding: 7,
                verticalPadding: 2.5
            )
            attachPill.fillColor = ProntoTheme.accent.withAlphaComponent(0.12)
            attachPill.hoverColor = ProntoTheme.accent.withAlphaComponent(0.20)
            attachPill.textColor = ProntoTheme.accent
            attachPill.onClick = { [weak self] in self?.attachFileClicked() }

            docsHeader.addArrangedSubview(dLbl)
            docsHeader.addArrangedSubview(NSView())
            docsHeader.addArrangedSubview(attachPill)
            stack.addArrangedSubview(docsHeader)
            docsHeader.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            if !item.attachments.isEmpty {
                docsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
                docsStack.orientation = .vertical
                docsStack.alignment = .leading
                docsStack.spacing = 4
                for doc in item.attachments {
                    let docPill = PillButton(
                        title: doc.title,
                        symbolName: "doc.fill",
                        symbolSize: 10 * scale,
                        font: .systemFont(ofSize: 11 * scale, weight: .medium),
                        horizontalPadding: 8,
                        verticalPadding: 4
                    )
                    docPill.fillColor = ProntoTheme.cardBackground(self)
                    docPill.borderColor = ProntoTheme.subtleBorder(self)
                    docPill.borderWidth = 1
                    docPill.textColor = ProntoTheme.primaryText(self)
                    docPill.onClick = { NSWorkspace.shared.open(doc.url) }
                    docsStack.addArrangedSubview(docPill)
                }
                stack.addArrangedSubview(docsStack)
            }

            // Save & Delete row
            let bottomRow = NSStackView()
            bottomRow.orientation = .horizontal
            bottomRow.alignment = .centerY

            let savePill = PillButton(
                title: "Save Changes",
                font: .systemFont(ofSize: 11.5 * scale, weight: .semibold),
                horizontalPadding: 11,
                verticalPadding: 5
            )
            savePill.fillColor = ProntoTheme.accent
            savePill.hoverColor = ProntoTheme.accent.withAlphaComponent(0.86)
            savePill.textColor = .white
            savePill.cornerRadius = 8
            savePill.onClick = { [weak self] in self?.saveClicked() }

            let delPill = PillButton(
                title: "Delete",
                font: .systemFont(ofSize: 11.5 * scale, weight: .semibold),
                horizontalPadding: 10,
                verticalPadding: 5
            )
            delPill.fillColor = ProntoTheme.overdueRed.withAlphaComponent(0.13)
            delPill.hoverColor = ProntoTheme.overdueRed.withAlphaComponent(0.22)
            delPill.textColor = ProntoTheme.overdueRed
            delPill.cornerRadius = 8
            delPill.onClick = { [weak self] in self?.deleteClicked() }

            bottomRow.addArrangedSubview(savePill)
            bottomRow.addArrangedSubview(NSView())
            bottomRow.addArrangedSubview(delPill)
            stack.addArrangedSubview(bottomRow)
            bottomRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    private func makeMetaRow(_ key: String, _ val: String, scale: CGFloat) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 8
        let kLbl = NSTextField(labelWithString: key)
        kLbl.font = .systemFont(ofSize: 11.5 * scale)
        kLbl.textColor = ProntoTheme.secondaryText(self)
        kLbl.alignment = .right
        kLbl.translatesAutoresizingMaskIntoConstraints = false
        kLbl.widthAnchor.constraint(equalToConstant: 48).isActive = true

        let vLbl = NSTextField(labelWithString: val)
        vLbl.font = .systemFont(ofSize: 12 * scale, weight: .medium)
        vLbl.textColor = ProntoTheme.primaryText(self)
        vLbl.lineBreakMode = .byTruncatingTail

        row.addArrangedSubview(kLbl)
        row.addArrangedSubview(vLbl)
        return row
    }

    private func attachFileClicked() {
        guard let item = currentItem else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                await vm.eventKit.attachFile(url: url, to: item)
                if let refreshed = vm.eventKit.allItems.first(where: { $0.id == item.id }) {
                    vm.selectedItem = refreshed
                }
                vm.showNotice("Attached \(url.lastPathComponent)")
                NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
            }
        }
    }

    private func saveClicked() {
        guard let item = currentItem else { return }
        let t = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let loc = locationField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let n = notesView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            await vm.eventKit.updateItemFields(
                item,
                title: t.isEmpty ? item.title : t,
                location: loc.isEmpty ? nil : loc,
                notes: n.isEmpty ? nil : n
            )
            if let refreshed = vm.eventKit.allItems.first(where: { $0.id == item.id }) {
                vm.selectedItem = refreshed
            }
            vm.showNotice("Saved “\(t.isEmpty ? item.title : t)”")
            NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
        }
    }

    private func deleteClicked() {
        guard let item = currentItem else { return }
        vm.requestDelete(item)
        NotificationCenter.default.post(name: .prontoNeedsRefresh, object: nil)
    }
}
