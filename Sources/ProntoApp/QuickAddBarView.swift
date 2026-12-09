import AppKit
import ProntoCore

@MainActor
final class QuickAddBarView: NSView, NSTextFieldDelegate, NSTextViewDelegate {
    private let vm: PopoverViewModel

    private let card = StyledBoxView()
    private let leadingIcon = NSImageView()
    private let mainField = NSTextField()
    private let helpButton = NSButton()
    private let notesSeparator = HairlineDivider()
    private let notesRow = NSView()
    private let notesIcon = NSImageView()
    private let notesScroll = NSScrollView()
    private let notesTextView = NSTextView()
    private let hintsStack = NSStackView()
    private var hintPills: [(pill: StyledBoxView, key: NSTextField, desc: NSTextField)] = []
    private let autocompleteBox = StyledBoxView()
    private let autocompleteStack = NSStackView()
    private let previewBox = StyledBoxView()
    private let previewStack = NSStackView()
    private let rootStack = NSStackView()

    private var helpPopover: NSPopover?
    private var notesHeightConstraint: NSLayoutConstraint!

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

        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.spacing = 6
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.topAnchor.constraint(equalTo: topAnchor),
            rootStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            rootStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            rootStack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        // Card container with subtle shadow
        card.cornerRadius = 11
        card.borderWidth = 1
        card.wantsLayer = true
        card.layer?.shadowColor = NSColor.black.cgColor
        card.layer?.shadowOpacity = 0.06
        card.layer?.shadowRadius = 6
        card.layer?.shadowOffset = CGSize(width: 0, height: -2)
        card.translatesAutoresizingMaskIntoConstraints = false
        rootStack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true

        let cardInner = NSStackView()
        cardInner.orientation = .vertical
        cardInner.spacing = 0
        cardInner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(cardInner)
        NSLayoutConstraint.activate([
            cardInner.topAnchor.constraint(equalTo: card.topAnchor),
            cardInner.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            cardInner.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            cardInner.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])

        // Top Input Row
        let topRow = NSView()
        topRow.translatesAutoresizingMaskIntoConstraints = false
        cardInner.addArrangedSubview(topRow)
        topRow.widthAnchor.constraint(equalTo: cardInner.widthAnchor).isActive = true

        leadingIcon.translatesAutoresizingMaskIntoConstraints = false
        leadingIcon.contentTintColor = ProntoTheme.accent
        topRow.addSubview(leadingIcon)

        mainField.isBordered = false
        mainField.drawsBackground = false
        mainField.focusRingType = .none
        mainField.delegate = self
        mainField.lineBreakMode = .byTruncatingTail
        mainField.translatesAutoresizingMaskIntoConstraints = false
        topRow.addSubview(mainField)

        helpButton.isBordered = false
        helpButton.bezelStyle = .inline
        helpButton.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: "What can I type?")
        helpButton.target = self
        helpButton.action = #selector(toggleHelpPopover)
        helpButton.toolTip = "What can I type?"
        helpButton.translatesAutoresizingMaskIntoConstraints = false
        topRow.addSubview(helpButton)

        NSLayoutConstraint.activate([
            topRow.heightAnchor.constraint(equalToConstant: 36),
            leadingIcon.leadingAnchor.constraint(equalTo: topRow.leadingAnchor, constant: 11),
            leadingIcon.centerYAnchor.constraint(equalTo: topRow.centerYAnchor),
            leadingIcon.widthAnchor.constraint(equalToConstant: 15),
            leadingIcon.heightAnchor.constraint(equalToConstant: 15),

            mainField.leadingAnchor.constraint(equalTo: leadingIcon.trailingAnchor, constant: 8),
            mainField.trailingAnchor.constraint(equalTo: helpButton.leadingAnchor, constant: -6),
            mainField.centerYAnchor.constraint(equalTo: topRow.centerYAnchor),

            helpButton.trailingAnchor.constraint(equalTo: topRow.trailingAnchor, constant: -10),
            helpButton.centerYAnchor.constraint(equalTo: topRow.centerYAnchor),
            helpButton.widthAnchor.constraint(equalToConstant: 18),
            helpButton.heightAnchor.constraint(equalToConstant: 18)
        ])

        // Separator + Notes Row
        cardInner.addArrangedSubview(notesSeparator)
        notesSeparator.widthAnchor.constraint(equalTo: cardInner.widthAnchor).isActive = true

        notesRow.translatesAutoresizingMaskIntoConstraints = false
        cardInner.addArrangedSubview(notesRow)
        notesRow.widthAnchor.constraint(equalTo: cardInner.widthAnchor).isActive = true

        notesIcon.image = NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: "Notes")
        notesIcon.translatesAutoresizingMaskIntoConstraints = false
        notesRow.addSubview(notesIcon)

        notesScroll.hasVerticalScroller = false
        notesScroll.drawsBackground = false
        notesScroll.borderType = .noBorder
        notesScroll.translatesAutoresizingMaskIntoConstraints = false

        notesTextView.drawsBackground = false
        notesTextView.isRichText = false
        notesTextView.font = .systemFont(ofSize: 12)
        notesTextView.delegate = self
        notesTextView.textContainerInset = NSSize(width: 0, height: 3)
        notesScroll.documentView = notesTextView
        notesRow.addSubview(notesScroll)

        notesHeightConstraint = notesRow.heightAnchor.constraint(equalToConstant: 28)
        NSLayoutConstraint.activate([
            notesHeightConstraint,
            notesIcon.leadingAnchor.constraint(equalTo: notesRow.leadingAnchor, constant: 12),
            notesIcon.topAnchor.constraint(equalTo: notesRow.topAnchor, constant: 8),
            notesIcon.widthAnchor.constraint(equalToConstant: 13),
            notesIcon.heightAnchor.constraint(equalToConstant: 13),

            notesScroll.leadingAnchor.constraint(equalTo: notesIcon.trailingAnchor, constant: 8),
            notesScroll.trailingAnchor.constraint(equalTo: notesRow.trailingAnchor, constant: -10),
            notesScroll.topAnchor.constraint(equalTo: notesRow.topAnchor, constant: 3),
            notesScroll.bottomAnchor.constraint(equalTo: notesRow.bottomAnchor, constant: -3)
        ])

        // Hints strip
        hintsStack.orientation = .horizontal
        hintsStack.spacing = 10
        hintsStack.edgeInsets = NSEdgeInsets(top: 1, left: 3, bottom: 0, right: 3)
        hintsStack.translatesAutoresizingMaskIntoConstraints = false
        for (kbd, desc) in [("⇥", "notes"), ("/", "calendar"), ("@", "person"), ("#", "place"), ("⌘J", "join")] {
            hintsStack.addArrangedSubview(makeHintItem(kbd: kbd, desc: desc))
        }
        rootStack.addArrangedSubview(hintsStack)

        // Autocomplete box
        autocompleteBox.cornerRadius = 9
        autocompleteBox.borderWidth = 1
        autocompleteBox.isHidden = true
        autocompleteBox.translatesAutoresizingMaskIntoConstraints = false
        autocompleteStack.orientation = .vertical
        autocompleteStack.spacing = 2
        autocompleteStack.translatesAutoresizingMaskIntoConstraints = false
        autocompleteBox.addSubview(autocompleteStack)
        NSLayoutConstraint.activate([
            autocompleteStack.topAnchor.constraint(equalTo: autocompleteBox.topAnchor, constant: 5),
            autocompleteStack.leadingAnchor.constraint(equalTo: autocompleteBox.leadingAnchor, constant: 5),
            autocompleteStack.trailingAnchor.constraint(equalTo: autocompleteBox.trailingAnchor, constant: -5),
            autocompleteStack.bottomAnchor.constraint(equalTo: autocompleteBox.bottomAnchor, constant: -5)
        ])
        rootStack.addArrangedSubview(autocompleteBox)
        autocompleteBox.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true

        // Live Draft / Patch Preview Box
        previewBox.cornerRadius = 10
        previewBox.borderWidth = 1
        previewBox.isHidden = true
        previewBox.translatesAutoresizingMaskIntoConstraints = false
        previewStack.orientation = .vertical
        previewStack.alignment = .leading
        previewStack.spacing = 6
        previewStack.translatesAutoresizingMaskIntoConstraints = false
        previewBox.addSubview(previewStack)
        NSLayoutConstraint.activate([
            previewStack.topAnchor.constraint(equalTo: previewBox.topAnchor, constant: 9),
            previewStack.leadingAnchor.constraint(equalTo: previewBox.leadingAnchor, constant: 10),
            previewStack.trailingAnchor.constraint(equalTo: previewBox.trailingAnchor, constant: -10),
            previewStack.bottomAnchor.constraint(equalTo: previewBox.bottomAnchor, constant: -9)
        ])
        rootStack.addArrangedSubview(previewBox)
        previewBox.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true
    }

    private func makeHintItem(kbd: String, desc: String) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 4
        row.alignment = .centerY

        let pill = StyledBoxView()
        pill.cornerRadius = 4
        pill.borderWidth = 0
        let kLabel = NSTextField(labelWithString: kbd)
        kLabel.font = .monospacedSystemFont(ofSize: 9.5, weight: .semibold)
        kLabel.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(kLabel)
        NSLayoutConstraint.activate([
            kLabel.topAnchor.constraint(equalTo: pill.topAnchor, constant: 1.5),
            kLabel.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -1.5),
            kLabel.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 4.5),
            kLabel.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -4.5)
        ])

        let dLabel = NSTextField(labelWithString: desc)
        dLabel.font = .systemFont(ofSize: 10.5)

        hintPills.append((pill, kLabel, dLabel))
        row.addArrangedSubview(pill)
        row.addArrangedSubview(dLabel)
        return row
    }

    func focusMainField() {
        window?.makeFirstResponder(mainField)
    }

    func toggleNotesFocus() {
        if window?.firstResponder === notesTextView {
            window?.makeFirstResponder(mainField)
        } else {
            window?.makeFirstResponder(notesTextView)
        }
    }

    var isEditingText: Bool {
        guard let responder = window?.firstResponder else { return false }
        return responder === mainField.currentEditor() || responder === notesTextView
    }

    func refresh() {
        let scale = vm.settings.textSize.scale
        card.fillColor = ProntoTheme.cardBackground(self)
        card.borderColor = ProntoTheme.accent.withAlphaComponent(0.28)
        card.layer?.shadowOpacity = ProntoTheme.isDark(self) ? 0.24 : 0.06
        helpButton.contentTintColor = ProntoTheme.secondaryText(self)
        notesIcon.contentTintColor = ProntoTheme.secondaryText(self)
        notesSeparator.needsDisplay = true

        mainField.font = .systemFont(ofSize: 13.5 * scale, weight: .medium)
        mainField.textColor = ProntoTheme.primaryText(self)
        notesTextView.font = .systemFont(ofSize: 12 * scale)
        notesTextView.textColor = ProntoTheme.primaryText(self)

        for item in hintPills {
            item.pill.fillColor = ProntoTheme.primaryText(self).withAlphaComponent(0.08)
            item.key.textColor = ProntoTheme.secondaryText(self)
            item.key.font = .monospacedSystemFont(ofSize: 9.5 * scale, weight: .semibold)
            item.desc.textColor = ProntoTheme.secondaryText(self)
            item.desc.font = .systemFont(ofSize: 10.5 * scale)
        }

        if let editingItem = vm.selectedItem {
            leadingIcon.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: "Edit")
            mainField.placeholderString = "Change “\(editingItem.title)”…"
            if mainField.stringValue != vm.changeText {
                mainField.stringValue = vm.changeText
            }
            notesSeparator.isHidden = true
            notesRow.isHidden = true
            hintsStack.isHidden = true
        } else {
            leadingIcon.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "Add")
            mainField.placeholderString = "Add event or reminder"
            if mainField.stringValue != vm.quickAddText {
                mainField.stringValue = vm.quickAddText
            }
            if notesTextView.string != vm.quickAddNotes {
                notesTextView.string = vm.quickAddNotes
            }
            notesSeparator.isHidden = false
            notesRow.isHidden = false
            hintsStack.isHidden = !(vm.quickAddText.isEmpty && vm.draftPreview == nil)
        }

        let lineCount = max(1, min(4, vm.quickAddNotes.components(separatedBy: .newlines).count))
        notesHeightConstraint.constant = CGFloat(lineCount) * 16 + 12

        rebuildAutocomplete()
        rebuildPreview()
    }

    private func rebuildAutocomplete() {
        autocompleteStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let options = (vm.selectedItem == nil) ? vm.autocompleteOptions : []
        autocompleteBox.isHidden = options.isEmpty
        autocompleteBox.fillColor = ProntoTheme.cardBackground(self)
        autocompleteBox.borderColor = ProntoTheme.subtleBorder(self)

        let scale = vm.settings.textSize.scale
        for (index, opt) in options.enumerated() {
            let sub = opt.subtitle.map { "  (\($0))" } ?? ""
            let pill = PillButton(
                title: "\(opt.displayTitle)\(sub)",
                symbolName: opt.colorHex != nil ? "circle.fill" : "person.crop.circle.fill",
                symbolSize: 10 * scale,
                font: .systemFont(ofSize: 12 * scale, weight: .medium),
                horizontalPadding: 8,
                verticalPadding: 5
            )
            pill.fillColor = .clear
            pill.hoverColor = ProntoTheme.primaryText(self).withAlphaComponent(0.06)
            pill.textColor = ProntoTheme.primaryText(self)
            pill.cornerRadius = 6
            pill.onClick = { [weak self] in
                guard let self else { return }
                let opts = self.vm.autocompleteOptions
                guard index < opts.count else { return }
                self.vm.applyAutocomplete(opts[index])
                self.refresh()
                self.focusMainField()
            }
            autocompleteStack.addArrangedSubview(pill)
            pill.widthAnchor.constraint(equalTo: autocompleteStack.widthAnchor).isActive = true
        }
    }

    private func rebuildPreview() {
        previewStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let scale = vm.settings.textSize.scale

        if vm.selectedItem != nil, let patch = vm.patchPreview, patch.hasChanges {
            previewBox.isHidden = false
            previewBox.fillColor = ProntoTheme.mint.withAlphaComponent(ProntoTheme.isDark(self) ? 0.14 : 0.09)
            previewBox.borderColor = ProntoTheme.mint.withAlphaComponent(0.35)

            let header = NSStackView()
            header.orientation = .horizontal
            let title = NSTextField(labelWithString: "Will change:")
            title.font = .systemFont(ofSize: 11 * scale, weight: .semibold)
            title.textColor = ProntoTheme.mint

            let applyPill = PillButton(
                title: "Apply ↩",
                font: .systemFont(ofSize: 11 * scale, weight: .bold),
                horizontalPadding: 9,
                verticalPadding: 3
            )
            applyPill.fillColor = ProntoTheme.mint
            applyPill.hoverColor = ProntoTheme.mint.withAlphaComponent(0.85)
            applyPill.textColor = .white
            applyPill.onClick = { [weak self] in
                Task { await self?.vm.submitPatch() }
            }

            header.addArrangedSubview(title)
            header.addArrangedSubview(NSView())
            header.addArrangedSubview(applyPill)
            previewStack.addArrangedSubview(header)
            header.widthAnchor.constraint(equalTo: previewStack.widthAnchor).isActive = true

            for line in patch.diffLines {
                let row = NSTextField(labelWithString: "\(line.label): \(line.before)  →  \(line.after)")
                row.font = .systemFont(ofSize: 11.5 * scale, weight: .medium)
                row.textColor = ProntoTheme.primaryText(self)
                row.lineBreakMode = .byTruncatingTail
                previewStack.addArrangedSubview(row)
            }
            return
        }

        if vm.selectedItem == nil, let draft = vm.draftPreview {
            previewBox.isHidden = false
            previewBox.fillColor = ProntoTheme.cardTint(self)
            previewBox.borderColor = ProntoTheme.accent.withAlphaComponent(0.30)

            // Row 1: Kind pill + title + /cal + Add ↩ pill
            let row1 = NSStackView()
            row1.orientation = .horizontal
            row1.alignment = .centerY
            row1.spacing = 6

            let isEv = (draft.kind == .event)
            let kindColor = isEv ? ProntoTheme.sky : ProntoTheme.amber
            let kindPill = PillButton(
                title: isEv ? "Event" : "Reminder",
                symbolName: isEv ? "calendar" : "checkmark.circle",
                symbolSize: 10 * scale,
                font: .systemFont(ofSize: 11 * scale, weight: .semibold),
                horizontalPadding: 8,
                verticalPadding: 3
            )
            kindPill.fillColor = kindColor.withAlphaComponent(0.16)
            kindPill.hoverColor = kindColor.withAlphaComponent(0.24)
            kindPill.textColor = kindColor
            kindPill.toolTip = "Click to switch between Event and Reminder"
            kindPill.onClick = { [weak self] in
                self?.vm.toggleDraftKind()
                self?.refresh()
            }

            let previewTitle = EventKitManager.enrichedTitle(from: draft)
            let titleLbl = NSTextField(labelWithString: previewTitle)
            titleLbl.font = .systemFont(ofSize: 13 * scale, weight: .semibold)
            titleLbl.textColor = ProntoTheme.primaryText(self)
            titleLbl.lineBreakMode = .byTruncatingTail

            row1.addArrangedSubview(kindPill)
            row1.addArrangedSubview(titleLbl)
            if let targetInfo = vm.eventKit.resolvedTargetCalendarInfo(query: draft.calendarQuery, kind: draft.kind) {
                let calBadge = NSTextField(labelWithString: "/\(targetInfo.title)")
                calBadge.font = .systemFont(ofSize: 10.5 * scale, weight: .semibold)
                calBadge.textColor = draft.calendarQuery != nil ? ProntoTheme.lilac : NSColor(hex: targetInfo.colorHex)
                calBadge.lineBreakMode = .byTruncatingTail
                row1.addArrangedSubview(calBadge)
            } else if let calQ = draft.calendarQuery {
                let calLbl = NSTextField(labelWithString: "/\(calQ)")
                calLbl.font = .systemFont(ofSize: 11 * scale, weight: .semibold)
                calLbl.textColor = ProntoTheme.lilac
                row1.addArrangedSubview(calLbl)
            }
            row1.addArrangedSubview(NSView())

            let addPill = PillButton(
                title: "Add ↩",
                font: .systemFont(ofSize: 11 * scale, weight: .bold),
                horizontalPadding: 9,
                verticalPadding: 3
            )
            addPill.fillColor = ProntoTheme.accent
            addPill.hoverColor = ProntoTheme.accent.withAlphaComponent(0.86)
            addPill.textColor = .white
            addPill.onClick = { [weak self] in
                Task { await self?.vm.submitQuickAdd() }
            }
            row1.addArrangedSubview(addPill)

            previewStack.addArrangedSubview(row1)
            row1.widthAnchor.constraint(equalTo: previewStack.widthAnchor).isActive = true

            // Row 2: time + place + repeat using clean SF symbols
            let df = DateFormatter()
            df.calendar = vm.activeCalendar
            df.timeZone = vm.activeCalendar.timeZone
            df.dateFormat = draft.isAllDay ? "EEE d MMM" : "EEE d MMM, h:mm a"

            let metaRow = NSStackView()
            metaRow.orientation = .horizontal
            metaRow.alignment = .centerY
            metaRow.spacing = 10

            let timeText: String
            if draft.isAllDay {
                timeText = "\(df.string(from: draft.startDate)) · All day"
            } else if draft.kind == .event && draft.endDate > draft.startDate {
                let endDF = DateFormatter()
                endDF.calendar = vm.activeCalendar
                endDF.timeZone = vm.activeCalendar.timeZone
                endDF.dateFormat = "h:mm a"
                timeText = "\(df.string(from: draft.startDate)) – \(endDF.string(from: draft.endDate))"
            } else {
                timeText = df.string(from: draft.startDate)
            }
            metaRow.addArrangedSubview(makeMetaChip(icon: "clock", text: timeText, scale: scale))
            if let loc = draft.locationQuery {
                metaRow.addArrangedSubview(makeMetaChip(icon: "mappin.and.ellipse", text: loc, scale: scale))
            }
            if let rec = draft.recurrence {
                metaRow.addArrangedSubview(makeMetaChip(icon: "repeat", text: rec.description, scale: scale))
            }
            previewStack.addArrangedSubview(metaRow)

            // Row 3: people & Invite pills
            if !draft.personQueries.isEmpty {
                let peopleRow = NSStackView()
                peopleRow.orientation = .horizontal
                peopleRow.spacing = 6
                for person in draft.personQueries {
                    let pillColor = person.shouldInvite ? ProntoTheme.mint : ProntoTheme.secondaryText(self)
                    let pill = PillButton(
                        title: "\(person.query) · \(person.shouldInvite ? "Invite" : "Link only")",
                        symbolName: person.shouldInvite ? "checkmark" : "plus",
                        symbolSize: 9.5 * scale,
                        font: .systemFont(ofSize: 10.5 * scale, weight: .semibold),
                        horizontalPadding: 8,
                        verticalPadding: 3
                    )
                    pill.fillColor = person.shouldInvite
                        ? ProntoTheme.mint.withAlphaComponent(0.18)
                        : ProntoTheme.primaryText(self).withAlphaComponent(0.07)
                    pill.textColor = pillColor
                    pill.toolTip = "Click or press ⌘I to toggle invite"
                    pill.onClick = { [weak self] in
                        self?.vm.togglePersonInvite(person.id)
                        self?.refresh()
                    }
                    peopleRow.addArrangedSubview(pill)
                }
                previewStack.addArrangedSubview(peopleRow)
            }
            return
        }

        previewBox.isHidden = true
    }

    private func makeMetaChip(icon: String, text: String, scale: CGFloat) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 4
        if let img = NSImage(systemSymbolName: icon, accessibilityDescription: nil) {
            let iv = NSImageView(image: img)
            iv.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10 * scale, weight: .medium)
            iv.contentTintColor = ProntoTheme.secondaryText(self)
            row.addArrangedSubview(iv)
        }
        let lbl = NSTextField(labelWithString: text)
        lbl.font = .systemFont(ofSize: 11.5 * scale)
        lbl.textColor = ProntoTheme.secondaryText(self)
        lbl.lineBreakMode = .byTruncatingTail
        row.addArrangedSubview(lbl)
        return row
    }

    @objc private func toggleHelpPopover() {
        if let pop = helpPopover, pop.isShown {
            pop.performClose(nil)
            return
        }
        let pop = NSPopover()
        pop.behavior = .transient
        let vc = CheatSheetViewController { [weak self] example in
            pop.performClose(nil)
            self?.vm.closeItemDetail()
            self?.vm.quickAddText = example
            self?.refresh()
            self?.focusMainField()
        }
        pop.contentViewController = vc
        pop.show(relativeTo: helpButton.bounds, of: helpButton, preferredEdge: .maxX)
        helpPopover = pop
    }

    // MARK: - NSTextFieldDelegate & NSTextViewDelegate

    func controlTextDidChange(_ obj: Notification) {
        if vm.selectedItem != nil {
            vm.changeText = mainField.stringValue
        } else {
            vm.quickAddText = mainField.stringValue
        }
        refresh()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            textView.unmarkText()
            if vm.selectedItem != nil {
                vm.changeText = textView.string
                Task { await vm.submitPatch() }
            } else {
                vm.quickAddText = textView.string
                Task { await vm.submitQuickAdd() }
            }
            return true
        }
        if commandSelector == #selector(NSResponder.insertTab(_:)) {
            if vm.selectedItem == nil {
                toggleNotesFocus()
                return true
            }
        }
        return false
    }

    func textDidChange(_ notification: Notification) {
        vm.quickAddNotes = notesTextView.string
        let lineCount = max(1, min(4, vm.quickAddNotes.components(separatedBy: .newlines).count))
        notesHeightConstraint.constant = CGFloat(lineCount) * 16 + 12
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            if flags.contains(.shift) {
                return false
            }
            Task { await vm.submitQuickAdd() }
            return true
        }
        if commandSelector == #selector(NSResponder.insertTab(_:)) || commandSelector == #selector(NSResponder.insertBacktab(_:)) {
            focusMainField()
            return true
        }
        return false
    }
}

@MainActor
private final class CheatSheetViewController: NSViewController {
    private let onPickExample: (String) -> Void

    init(onPickExample: @escaping (String) -> Void) {
        self.onPickExample = onPickExample
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = FlippedView(frame: NSRect(x: 0, y: 0, width: 350, height: 350))
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14)
        ])

        let header = NSTextField(labelWithString: "What you can type")
        header.font = .systemFont(ofSize: 14, weight: .bold)
        stack.addArrangedSubview(header)

        let items: [(String, String, String)] = [
            ("todo / task / remind me to …", "Makes a reminder instead of an event", "remind me to call Mom tomorrow at 6pm"),
            ("Lunch with Gaile Friday 1pm for 90 min", "Meals get default times; set length", "Lunch with Gaile Friday 1pm for 90 min"),
            ("Dentist 18th at 3pm alert 1 hour before", "Day of month + alert", "Dentist 18th at 3pm alert 1 hour before"),
            ("Standup every weekday at 9:30 /work", "Repeats & picks calendar", "Standup every weekday at 9:30 /work"),
            ("Coffee @gaile tomorrow 10am #blue bottle", "Invites contact & sets place", "Coffee @gaile tomorrow 10am #blue bottle"),
            ("push it to Friday / at 4 / move to Home", "Open any item & type what's different", "Lunch with Gaile Friday 1pm")
        ]

        for (title, desc, sample) in items {
            let btn = NSButton(title: title, target: self, action: #selector(pickExample(_:)))
            btn.isBordered = false
            btn.alignment = .left
            btn.font = .monospacedSystemFont(ofSize: 11.5, weight: .semibold)
            btn.contentTintColor = ProntoTheme.accent
            btn.identifier = NSUserInterfaceItemIdentifier(sample)

            let sub = NSTextField(labelWithString: desc)
            sub.font = .systemFont(ofSize: 11)
            sub.textColor = .secondaryLabelColor

            stack.addArrangedSubview(btn)
            stack.addArrangedSubview(sub)
        }

        let sep = HairlineDivider()
        stack.addArrangedSubview(sep)
        sep.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let keys = NSTextField(wrappingLabelWithString: "Shortcuts: ⌥⌘N Open · ⌘J Join · ⌘F Search · ⌘Z Undo · ⌘T Today · ⌘1–⌘9 Groups · ⌘+/⌘− Text Size · ⌘V Paste screenshot")
        keys.font = .systemFont(ofSize: 11)
        keys.textColor = .secondaryLabelColor
        stack.addArrangedSubview(keys)

        self.view = root
    }

    @objc private func pickExample(_ sender: NSButton) {
        guard let sample = sender.identifier?.rawValue else { return }
        onPickExample(sample)
    }
}
