import AppKit
import ProntoCore

@MainActor
final class QuickAddBarView: NSView, NSTextFieldDelegate, NSTextViewDelegate, NSPopoverDelegate {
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
    private let previewTitleField = NSTextField()
    private let rootStack = NSStackView()

    private var helpPopover: NSPopover?
    private var timeEditorPopover: NSPopover?
    private var personEditorPopover: NSPopover?
    private var notesHeightConstraint: NSLayoutConstraint!
    private var highlightedAutocompleteIndex: Int = 0
    private var autocompleteDismissed: Bool = false

    var cardAnchorView: NSView { card }
    var autocompleteOverlayView: NSView { autocompleteBox }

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
        mainField.usesSingleLineMode = true
        mainField.cell?.isScrollable = true
        mainField.lineBreakMode = .byClipping
        mainField.setContentHuggingPriority(.init(1), for: .horizontal)
        mainField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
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

        // Floating Autocomplete overlay (attached inside PopoverViewController above mainStack so layout never shifts)
        autocompleteBox.cornerRadius = 9
        autocompleteBox.borderWidth = 1
        autocompleteBox.isHidden = true
        autocompleteBox.wantsLayer = true
        autocompleteBox.layer?.shadowColor = NSColor.black.cgColor
        autocompleteBox.layer?.shadowOpacity = 0.20
        autocompleteBox.layer?.shadowRadius = 10
        autocompleteBox.layer?.shadowOffset = CGSize(width: 0, height: -4)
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

        // Live Draft / Patch Preview Box
        previewBox.cornerRadius = 10
        previewBox.borderWidth = 1
        previewBox.isHidden = true
        previewBox.translatesAutoresizingMaskIntoConstraints = false
        previewStack.orientation = .vertical
        previewStack.alignment = .leading
        previewStack.spacing = 6
        previewStack.translatesAutoresizingMaskIntoConstraints = false
        previewTitleField.isBordered = false
        previewTitleField.drawsBackground = false
        previewTitleField.focusRingType = .none
        previewTitleField.lineBreakMode = .byTruncatingTail
        previewTitleField.placeholderString = "Title"
        previewTitleField.toolTip = "Click to edit title"
        previewTitleField.delegate = self
        previewTitleField.setContentHuggingPriority(.init(1), for: .horizontal)
        previewTitleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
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
        return responder === mainField.currentEditor()
            || responder === notesTextView
            || responder === previewTitleField.currentEditor()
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

    func dismissAutocompleteIfOpen() -> Bool {
        guard !autocompleteBox.isHidden else { return false }
        autocompleteDismissed = true
        autocompleteBox.isHidden = true
        return true
    }

    private func rebuildAutocomplete() {
        autocompleteStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let options = (vm.selectedItem == nil && !autocompleteDismissed) ? vm.autocompleteOptions : []
        autocompleteBox.isHidden = options.isEmpty
        if options.isEmpty {
            highlightedAutocompleteIndex = 0
            return
        }
        highlightedAutocompleteIndex = min(max(0, highlightedAutocompleteIndex), options.count - 1)
        autocompleteBox.fillColor = ProntoTheme.cardBackground(self)
        autocompleteBox.borderColor = ProntoTheme.subtleBorder(self)
        autocompleteBox.layer?.shadowOpacity = ProntoTheme.isDark(self) ? 0.36 : 0.14

        let scale = vm.settings.textSize.scale
        for (index, opt) in options.enumerated() {
            let sub = opt.subtitle.map { "  (\($0))" } ?? ""
            let isSelected = (index == highlightedAutocompleteIndex)
            let pill = PillButton(
                title: "\(opt.displayTitle)\(sub)",
                symbolName: opt.colorHex != nil ? "circle.fill" : "person.crop.circle.fill",
                symbolSize: 10 * scale,
                font: .systemFont(ofSize: 12 * scale, weight: isSelected ? .semibold : .medium),
                horizontalPadding: 8,
                verticalPadding: 5,
                truncatesTitle: true
            )
            pill.fillColor = isSelected ? ProntoTheme.primaryText(self).withAlphaComponent(0.11) : .clear
            pill.hoverColor = ProntoTheme.primaryText(self).withAlphaComponent(0.08)
            pill.textColor = ProntoTheme.primaryText(self)
            pill.cornerRadius = 6
            pill.onClick = { [weak self] in
                self?.commitAutocomplete(at: index)
            }
            autocompleteStack.addArrangedSubview(pill)
            pill.widthAnchor.constraint(equalTo: autocompleteStack.widthAnchor).isActive = true
        }
    }

    private func commitAutocomplete(at index: Int) {
        let opts = vm.autocompleteOptions
        guard index >= 0 && index < opts.count else { return }
        vm.applyAutocomplete(opts[index])
        highlightedAutocompleteIndex = 0
        autocompleteDismissed = false
        refresh()
        focusMainField()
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

            let previewTitle = (vm.customDraftTitle != nil)
                ? draft.title
                : EventKitManager.enrichedTitle(from: draft)
            previewTitleField.font = .systemFont(ofSize: 13 * scale, weight: .semibold)
            previewTitleField.textColor = ProntoTheme.primaryText(self)
            if window?.firstResponder !== previewTitleField.currentEditor(),
               previewTitleField.stringValue != previewTitle {
                previewTitleField.stringValue = previewTitle
            }

            row1.addArrangedSubview(kindPill)
            row1.addArrangedSubview(previewTitleField)
            if let targetInfo = vm.eventKit.resolvedTargetCalendarInfo(query: draft.calendarQuery, kind: draft.kind) {
                let calBtn = PillButton(
                    title: "/\(targetInfo.title)",
                    font: .systemFont(ofSize: 10.5 * scale, weight: .semibold),
                    horizontalPadding: 6,
                    verticalPadding: 2
                )
                calBtn.fillColor = NSColor(hex: targetInfo.colorHex).withAlphaComponent(0.14)
                calBtn.hoverColor = NSColor(hex: targetInfo.colorHex).withAlphaComponent(0.24)
                calBtn.textColor = draft.calendarQuery != nil ? ProntoTheme.lilac : NSColor(hex: targetInfo.colorHex)
                calBtn.toolTip = "Click to change destination calendar"
                calBtn.onClick = { [weak self] in
                    self?.showDraftCalendarMenu(anchor: calBtn, kind: draft.kind, selectedId: targetInfo.id)
                }
                row1.addArrangedSubview(calBtn)
            } else if let calQ = draft.calendarQuery {
                let calBtn = PillButton(
                    title: "/\(calQ)",
                    font: .systemFont(ofSize: 10.5 * scale, weight: .semibold),
                    horizontalPadding: 6,
                    verticalPadding: 2
                )
                calBtn.fillColor = ProntoTheme.lilac.withAlphaComponent(0.14)
                calBtn.textColor = ProntoTheme.lilac
                calBtn.toolTip = "Click to change destination calendar"
                calBtn.onClick = { [weak self] in
                    self?.showDraftCalendarMenu(anchor: calBtn, kind: draft.kind, selectedId: nil)
                }
                row1.addArrangedSubview(calBtn)
            }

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

            // Row 2: interactive date/time, place & repeat chips
            let df = DateFormatter()
            df.calendar = vm.activeCalendar
            df.timeZone = vm.activeCalendar.timeZone
            df.dateFormat = draft.isAllDay ? "EEE d MMM" : "EEE d MMM, h:mm a"

            let metaRow = NSStackView()
            metaRow.orientation = .horizontal
            metaRow.alignment = .centerY
            metaRow.spacing = 6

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
            let timeChip = PillButton(
                title: timeText,
                symbolName: "clock",
                symbolSize: 10 * scale,
                font: .systemFont(ofSize: 11 * scale, weight: .medium),
                horizontalPadding: 7,
                verticalPadding: 2.5
            )
            timeChip.fillColor = ProntoTheme.primaryText(self).withAlphaComponent(0.06)
            timeChip.hoverColor = ProntoTheme.primaryText(self).withAlphaComponent(0.12)
            timeChip.textColor = ProntoTheme.secondaryText(self)
            timeChip.toolTip = "Click to edit date & time"
            timeChip.onClick = { [weak self] in
                self?.toggleDraftTimePopover(anchor: timeChip, draft: draft)
            }
            metaRow.addArrangedSubview(timeChip)

            if let loc = draft.locationQuery {
                metaRow.addArrangedSubview(makeMetaChip(icon: "mappin.and.ellipse", text: loc, scale: scale))
            }

            let recLabel = draft.recurrence?.description ?? "Repeat"
            let recChip = PillButton(
                title: recLabel,
                symbolName: "repeat",
                symbolSize: 9.5 * scale,
                font: .systemFont(ofSize: 10.5 * scale, weight: draft.recurrence != nil ? .semibold : .medium),
                horizontalPadding: 7,
                verticalPadding: 2.5
            )
            recChip.fillColor = draft.recurrence != nil
                ? ProntoTheme.lilac.withAlphaComponent(0.16)
                : ProntoTheme.primaryText(self).withAlphaComponent(0.05)
            recChip.hoverColor = ProntoTheme.primaryText(self).withAlphaComponent(0.12)
            recChip.textColor = draft.recurrence != nil ? ProntoTheme.lilac : ProntoTheme.secondaryText(self)
            recChip.toolTip = "Click to change repeat"
            recChip.onClick = { [weak self] in
                self?.showDraftRecurrenceMenu(anchor: recChip)
            }
            metaRow.addArrangedSubview(recChip)
            previewStack.addArrangedSubview(metaRow)
            metaRow.widthAnchor.constraint(lessThanOrEqualTo: previewStack.widthAnchor).isActive = true

            // Row 3: editable @ contact pills + Add Person button
            let people = vm.draftPeople
            let peopleRow = NSStackView()
            peopleRow.orientation = .horizontal
            peopleRow.alignment = .centerY
            peopleRow.spacing = 6
            for person in people {
                let pillColor = person.shouldInvite ? ProntoTheme.mint : ProntoTheme.secondaryText(self)
                let pill = PillButton(
                    title: "\(person.displayName) · \(person.shouldInvite ? "Invite" : "Link")",
                    symbolName: person.shouldInvite ? "person.crop.circle.badge.checkmark" : "person.crop.circle",
                    symbolSize: 10 * scale,
                    font: .systemFont(ofSize: 10.5 * scale, weight: .semibold),
                    horizontalPadding: 7,
                    verticalPadding: 3,
                    truncatesTitle: true
                )
                pill.fillColor = person.shouldInvite
                    ? ProntoTheme.mint.withAlphaComponent(0.18)
                    : ProntoTheme.primaryText(self).withAlphaComponent(0.07)
                pill.hoverColor = person.shouldInvite
                    ? ProntoTheme.mint.withAlphaComponent(0.28)
                    : ProntoTheme.primaryText(self).withAlphaComponent(0.14)
                pill.textColor = pillColor
                pill.toolTip = "Click to change contact, edit name/email, or remove"
                pill.onClick = { [weak self] in
                    self?.toggleDraftPersonPopover(anchor: pill, editing: person)
                }
                peopleRow.addArrangedSubview(pill)
            }

            let addPersonBtn = PillButton(
                title: people.isEmpty ? "Person" : "",
                symbolName: "person.badge.plus",
                symbolSize: 10 * scale,
                font: .systemFont(ofSize: 10.5 * scale, weight: .medium),
                horizontalPadding: 6,
                verticalPadding: 3
            )
            addPersonBtn.fillColor = ProntoTheme.primaryText(self).withAlphaComponent(0.05)
            addPersonBtn.hoverColor = ProntoTheme.primaryText(self).withAlphaComponent(0.12)
            addPersonBtn.textColor = ProntoTheme.secondaryText(self)
            addPersonBtn.toolTip = "Add or pick a contact"
            addPersonBtn.onClick = { [weak self] in
                self?.toggleDraftPersonPopover(anchor: addPersonBtn, editing: nil)
            }
            if people.isEmpty {
                metaRow.addArrangedSubview(addPersonBtn)
            } else {
                peopleRow.addArrangedSubview(addPersonBtn)
                previewStack.addArrangedSubview(peopleRow)
                peopleRow.widthAnchor.constraint(lessThanOrEqualTo: previewStack.widthAnchor).isActive = true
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

    private func showDraftCalendarMenu(anchor: NSView, kind: ItemKind, selectedId: String?) {
        let pool = (kind == .event ? vm.eventKit.calendars : vm.eventKit.reminderLists)
            .filter(\.allowsContentModifications)
        let menu = NSMenu()
        for cal in pool {
            let mi = NSMenuItem(title: "\(cal.title) (\(cal.accountTitle))", action: #selector(draftCalendarPicked(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = cal.title
            mi.state = (cal.id == selectedId) ? .on : .off
            menu.addItem(mi)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 4), in: anchor)
    }

    @objc private func draftCalendarPicked(_ sender: NSMenuItem) {
        guard let title = sender.representedObject as? String else { return }
        vm.setDraftCalendar(title)
        refresh()
    }

    private func showDraftRecurrenceMenu(anchor: NSView) {
        let menu = NSMenu()
        let options: [(title: String, spec: RecurrenceSpec?)] = [
            ("Does not repeat", nil),
            ("Every day", RecurrenceSpec(frequency: .daily, interval: 1, description: "Every day")),
            ("Every weekday", RecurrenceSpec(frequency: .weekly, interval: 1, daysOfWeek: [2, 3, 4, 5, 6], description: "Every weekday")),
            ("Every week", RecurrenceSpec(frequency: .weekly, interval: 1, description: "Every week")),
            ("Every 2 weeks", RecurrenceSpec(frequency: .weekly, interval: 2, description: "Every 2 weeks")),
            ("Every month", RecurrenceSpec(frequency: .monthly, interval: 1, description: "Every month")),
            ("Every year", RecurrenceSpec(frequency: .yearly, interval: 1, description: "Every year"))
        ]
        for opt in options {
            let mi = NSMenuItem(title: opt.title, action: #selector(draftRecurrencePicked(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = opt.spec
            mi.state = (vm.draftPreview?.recurrence?.description == opt.spec?.description) ? .on : .off
            menu.addItem(mi)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 4), in: anchor)
    }

    @objc private func draftRecurrencePicked(_ sender: NSMenuItem) {
        vm.setDraftRecurrence(sender.representedObject as? RecurrenceSpec)
        refresh()
    }

    private func toggleDraftTimePopover(anchor: NSView, draft: ParsedQuickAdd) {
        if let pop = timeEditorPopover, pop.isShown {
            pop.performClose(nil)
            return
        }
        let pop = NSPopover()
        pop.behavior = .transient
        pop.delegate = self
        let vc = DraftTimeEditorViewController(
            kind: draft.kind,
            startDate: draft.startDate,
            endDate: draft.endDate,
            isAllDay: draft.isAllDay,
            timeZone: vm.activeCalendar.timeZone,
            onApply: { [weak self] newStart, newEnd, newAllDay in
                pop.performClose(nil)
                self?.vm.setDraftSchedule(start: newStart, end: newEnd, isAllDay: newAllDay)
                self?.refresh()
            }
        )
        pop.contentViewController = vc
        pop.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        timeEditorPopover = pop
    }

    private func toggleDraftPersonPopover(anchor: NSView, editing: DraftPersonDisplay?) {
        if let pop = personEditorPopover, pop.isShown {
            pop.performClose(nil)
            return
        }
        let pop = NSPopover()
        pop.behavior = .transient
        pop.delegate = self
        let vc = DraftPersonEditorViewController(
            contacts: vm.contacts,
            person: editing,
            onSave: { [weak self] name, email, phone, shouldInvite in
                pop.performClose(nil)
                guard let self else { return }
                if let editing {
                    self.vm.updateDraftPerson(
                        id: editing.id,
                        isCustomAdded: editing.isCustomAdded,
                        displayName: name,
                        email: email,
                        phone: phone,
                        shouldInvite: shouldInvite
                    )
                } else {
                    self.vm.addCustomDraftPerson(
                        displayName: name,
                        email: email,
                        phone: phone,
                        shouldInvite: shouldInvite
                    )
                }
                self.refresh()
            },
            onRemove: editing == nil ? nil : { [weak self] in
                pop.performClose(nil)
                guard let self, let editing else { return }
                self.vm.removeDraftPerson(id: editing.id, isCustomAdded: editing.isCustomAdded)
                self.refresh()
            }
        )
        pop.contentViewController = vc
        pop.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        personEditorPopover = pop
    }

    func popoverDidClose(_ notification: Notification) {
        if (notification.object as? NSPopover) === timeEditorPopover {
            timeEditorPopover = nil
        } else if (notification.object as? NSPopover) === personEditorPopover {
            personEditorPopover = nil
        }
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
        if let tf = obj.object as? NSTextField, tf === previewTitleField {
            vm.setDraftTitle(previewTitleField.stringValue)
            return
        }
        autocompleteDismissed = false
        if vm.selectedItem != nil {
            vm.changeText = mainField.stringValue
        } else {
            vm.quickAddText = mainField.stringValue
        }
        refresh()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if control === previewTitleField {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                textView.unmarkText()
                vm.setDraftTitle(textView.string)
                Task { await vm.submitQuickAdd() }
                return true
            }
            return false
        }

        if vm.selectedItem == nil && !autocompleteBox.isHidden {
            let options = vm.autocompleteOptions
            if !options.isEmpty {
                if commandSelector == #selector(NSResponder.moveDown(_:)) {
                    highlightedAutocompleteIndex = min(options.count - 1, highlightedAutocompleteIndex + 1)
                    rebuildAutocomplete()
                    return true
                }
                if commandSelector == #selector(NSResponder.moveUp(_:)) {
                    highlightedAutocompleteIndex = max(0, highlightedAutocompleteIndex - 1)
                    rebuildAutocomplete()
                    return true
                }
                if commandSelector == #selector(NSResponder.insertNewline(_:))
                    || commandSelector == #selector(NSResponder.insertTab(_:)) {
                    textView.unmarkText()
                    commitAutocomplete(at: highlightedAutocompleteIndex)
                    return true
                }
                if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                    _ = dismissAutocompleteIfOpen()
                    return true
                }
            }
        }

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

        let keys = NSTextField(wrappingLabelWithString: "Shortcuts: ⌥⌘N Open · ⌘J Join · ⌘F Search · ⌘Z Undo · ⌘T Today · ⌥↑↓ Agenda · ⌘D Duplicate · ⌘⌫ Delete · ⌘1–⌘9 Groups · ⌘+/⌘− Text Size · ⌘V Paste screenshot")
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

@MainActor
private final class DraftTimeEditorViewController: NSViewController {
    private let kind: ItemKind
    private let startPicker = NSDatePicker()
    private let endPicker = NSDatePicker()
    private let allDayCheckbox = NSButton(checkboxWithTitle: "All day", target: nil, action: nil)
    private let onApply: (Date, Date, Bool) -> Void
    private var lastDuration: TimeInterval

    init(
        kind: ItemKind,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool,
        timeZone: TimeZone,
        onApply: @escaping (Date, Date, Bool) -> Void
    ) {
        self.kind = kind
        self.onApply = onApply
        self.lastDuration = max(1800, endDate.timeIntervalSince(startDate))
        super.init(nibName: nil, bundle: nil)

        startPicker.datePickerStyle = .textFieldAndStepper
        startPicker.datePickerElements = isAllDay ? [.yearMonthDay] : [.yearMonthDay, .hourMinute]
        startPicker.timeZone = timeZone
        startPicker.dateValue = startDate
        startPicker.target = self
        startPicker.action = #selector(startChanged)

        endPicker.datePickerStyle = .textFieldAndStepper
        endPicker.datePickerElements = [.yearMonthDay, .hourMinute]
        endPicker.timeZone = timeZone
        endPicker.dateValue = max(startDate, endDate)
        endPicker.target = self
        endPicker.action = #selector(endChanged)

        allDayCheckbox.state = isAllDay ? .on : .off
        allDayCheckbox.target = self
        allDayCheckbox.action = #selector(allDayChanged)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = FlippedView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        let titleLbl = NSTextField(labelWithString: kind == .reminder ? "Edit Reminder Time" : "Edit Date & Time")
        titleLbl.font = .systemFont(ofSize: 12, weight: .bold)
        stack.addArrangedSubview(titleLbl)
        stack.addArrangedSubview(allDayCheckbox)

        let startRow = makePickerRow(label: kind == .reminder ? "Due:" : "Starts:", picker: startPicker)
        stack.addArrangedSubview(startRow)
        startRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        if kind == .event {
            let endRow = makePickerRow(label: "Ends:", picker: endPicker)
            stack.addArrangedSubview(endRow)
            endRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        syncAllDayState()

        let btnRow = NSStackView()
        btnRow.orientation = .horizontal
        let applyBtn = PillButton(title: "Apply", font: .systemFont(ofSize: 11, weight: .semibold), horizontalPadding: 10, verticalPadding: 4)
        applyBtn.fillColor = ProntoTheme.accent
        applyBtn.textColor = .white
        applyBtn.onClick = { [weak self] in
            guard let self else { return }
            self.onApply(self.startPicker.dateValue, self.endPicker.dateValue, self.allDayCheckbox.state == .on)
        }
        btnRow.addArrangedSubview(NSView())
        btnRow.addArrangedSubview(applyBtn)
        stack.addArrangedSubview(btnRow)
        btnRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: 256),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12)
        ])
        self.view = root
    }

    private func makePickerRow(label: String, picker: NSDatePicker) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        let lbl = NSTextField(labelWithString: label)
        lbl.font = .systemFont(ofSize: 11.5, weight: .medium)
        lbl.translatesAutoresizingMaskIntoConstraints = false
        lbl.widthAnchor.constraint(equalToConstant: 46).isActive = true
        row.addArrangedSubview(lbl)
        row.addArrangedSubview(picker)
        return row
    }

    private func syncAllDayState() {
        let allDay = (allDayCheckbox.state == .on)
        startPicker.datePickerElements = allDay ? [.yearMonthDay] : [.yearMonthDay, .hourMinute]
        endPicker.isEnabled = !allDay
    }

    @objc private func allDayChanged() {
        syncAllDayState()
    }

    @objc private func startChanged() {
        if endPicker.dateValue <= startPicker.dateValue {
            endPicker.dateValue = startPicker.dateValue.addingTimeInterval(lastDuration)
        }
    }

    @objc private func endChanged() {
        if endPicker.dateValue > startPicker.dateValue {
            lastDuration = endPicker.dateValue.timeIntervalSince(startPicker.dateValue)
        }
    }
}

@MainActor
private final class DraftPersonEditorViewController: NSViewController, NSTextFieldDelegate {
    private let contacts: ContactsService
    private let initialPerson: DraftPersonDisplay?
    private let onSave: (String, String?, String?, Bool) -> Void
    private let onRemove: (() -> Void)?

    private let nameField = NSTextField()
    private let emailField = NSTextField()
    private let inviteCheckbox = NSButton(checkboxWithTitle: "Include / Invite person", target: nil, action: nil)
    private let matchesStack = NSStackView()
    private var selectedPhone: String?

    init(
        contacts: ContactsService,
        person: DraftPersonDisplay?,
        onSave: @escaping (String, String?, String?, Bool) -> Void,
        onRemove: (() -> Void)?
    ) {
        self.contacts = contacts
        self.initialPerson = person
        self.selectedPhone = person?.phone
        self.onSave = onSave
        self.onRemove = onRemove
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = FlippedView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .centerY
        let titleLbl = NSTextField(labelWithString: initialPerson == nil ? "Add Contact" : "Edit Contact")
        titleLbl.font = .systemFont(ofSize: 12, weight: .bold)
        header.addArrangedSubview(titleLbl)
        header.addArrangedSubview(NSView())
        if let onRemove {
            let removeBtn = PillButton(
                title: "Remove",
                symbolName: "trash",
                symbolSize: 9.5,
                font: .systemFont(ofSize: 10.5, weight: .semibold),
                horizontalPadding: 7,
                verticalPadding: 2.5
            )
            removeBtn.fillColor = ProntoTheme.overdueRed.withAlphaComponent(0.14)
            removeBtn.hoverColor = ProntoTheme.overdueRed.withAlphaComponent(0.24)
            removeBtn.textColor = ProntoTheme.overdueRed
            removeBtn.onClick = onRemove
            header.addArrangedSubview(removeBtn)
        }
        stack.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        nameField.placeholderString = "Search contacts or enter name"
        nameField.stringValue = initialPerson?.displayName ?? ""
        nameField.bezelStyle = .roundedBezel
        nameField.delegate = self
        stack.addArrangedSubview(nameField)
        nameField.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        emailField.placeholderString = "Email (optional)"
        emailField.stringValue = initialPerson?.email ?? ""
        emailField.bezelStyle = .roundedBezel
        stack.addArrangedSubview(emailField)
        emailField.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        inviteCheckbox.state = (initialPerson?.shouldInvite ?? true) ? .on : .off
        stack.addArrangedSubview(inviteCheckbox)

        matchesStack.orientation = .vertical
        matchesStack.alignment = .leading
        matchesStack.spacing = 3
        stack.addArrangedSubview(matchesStack)
        matchesStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let btnRow = NSStackView()
        btnRow.orientation = .horizontal
        let saveBtn = PillButton(
            title: initialPerson == nil ? "Add" : "Save",
            font: .systemFont(ofSize: 11, weight: .semibold),
            horizontalPadding: 10,
            verticalPadding: 4
        )
        saveBtn.fillColor = ProntoTheme.accent
        saveBtn.textColor = .white
        saveBtn.onClick = { [weak self] in self?.submit() }
        btnRow.addArrangedSubview(NSView())
        btnRow.addArrangedSubview(saveBtn)
        stack.addArrangedSubview(btnRow)
        btnRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: 268),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12)
        ])

        reloadMatches()
        self.view = root
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(nameField)
    }

    func controlTextDidChange(_ obj: Notification) {
        reloadMatches()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            submit()
            return true
        }
        return false
    }

    private func reloadMatches() {
        matchesStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let q = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let hits = contacts.search(q, limit: 5)
        guard !hits.isEmpty else { return }

        let hdr = NSTextField(labelWithString: "Matching Contacts")
        hdr.font = .systemFont(ofSize: 10.5, weight: .semibold)
        hdr.textColor = .secondaryLabelColor
        matchesStack.addArrangedSubview(hdr)

        for hit in hits {
            let sub = (hit.email ?? hit.phone).map { " · \($0)" } ?? ""
            let rowBtn = PillButton(
                title: "\(hit.fullName)\(sub)",
                symbolName: "person.crop.circle.fill",
                symbolSize: 10,
                font: .systemFont(ofSize: 11, weight: .medium),
                horizontalPadding: 7,
                verticalPadding: 3.5,
                truncatesTitle: true
            )
            rowBtn.fillColor = ProntoTheme.primaryText(view).withAlphaComponent(0.06)
            rowBtn.hoverColor = ProntoTheme.primaryText(view).withAlphaComponent(0.13)
            rowBtn.textColor = ProntoTheme.primaryText(view)
            rowBtn.onClick = { [weak self] in
                guard let self else { return }
                self.nameField.stringValue = hit.fullName
                self.emailField.stringValue = hit.email ?? ""
                self.selectedPhone = hit.phone
                self.reloadMatches()
            }
            matchesStack.addArrangedSubview(rowBtn)
            rowBtn.widthAnchor.constraint(equalTo: matchesStack.widthAnchor).isActive = true
        }
    }

    private func submit() {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let email = emailField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave(name, email.isEmpty ? nil : email, selectedPhone, inviteCheckbox.state == .on)
    }
}
