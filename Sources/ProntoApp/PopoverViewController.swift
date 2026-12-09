import AppKit
import Darwin
import ProntoCore

@MainActor
final class PopoverViewController: NSViewController, NSTextFieldDelegate, NSPopoverDelegate {
    private let vm: PopoverViewModel
    private let onOpenSettings: (Int) -> Void
    private let onResizeStart: () -> Void
    private let onResizeDeltaY: (CGFloat) -> Void
    private let onResizeEnd: () -> Void

    private let rootView = DropReceivingRootView()
    private let bannerBox = StyledBoxView()
    private let bannerLabel = NSTextField(labelWithString: "")
    private let quickAddBar: QuickAddBarView
    private let monthGrid: MonthCalendarGridView
    private let agendaList: AgendaListView
    private let detailView: ItemDetailView
    private let dividerLine = HairlineDivider()

    // Search panel
    private let searchContainer = NSStackView()
    private let searchField = NSTextField()
    private let searchResultsStack = NSStackView()

    // Toast & Footer
    private let toastWrap = NSView()
    private let toastBox = StyledBoxView()
    private let toastLabel = NSTextField(labelWithString: "")
    private let toastUndoBtn = PillButton(title: "Undo ⌘Z", font: .systemFont(ofSize: 11, weight: .bold), horizontalPadding: 8, verticalPadding: 3)

    private let footerCapsule = NSVisualEffectView()
    private let calPill = FooterActionButton(symbolName: "calendar", shortcut: "⌘0", tooltip: "Open Apple Calendar (⌘0)")
    private let remPill = FooterActionButton(symbolName: "checklist", shortcut: "⌘R", tooltip: "Open Apple Reminders (⌘R)")
    private let searchPill = FooterActionButton(symbolName: "magnifyingglass", shortcut: "⌘F", tooltip: "Search (⌘F)")
    private let groupPill = FooterGroupButton()
    private let gearGlass = NSVisualEffectView()
    private let gearButton = NSButton()

    private var itemsObserver: NSObjectProtocol?
    private var refreshObserver: NSObjectProtocol?
    private var filterPopover: NSPopover?
    private var widthConstraint: NSLayoutConstraint?

    init(
        vm: PopoverViewModel,
        onOpenSettings: @escaping (Int) -> Void,
        onResizeStart: @escaping () -> Void,
        onResizeDeltaY: @escaping (CGFloat) -> Void,
        onResizeEnd: @escaping () -> Void
    ) {
        self.vm = vm
        self.onOpenSettings = onOpenSettings
        self.onResizeStart = onResizeStart
        self.onResizeDeltaY = onResizeDeltaY
        self.onResizeEnd = onResizeEnd
        self.quickAddBar = QuickAddBarView(vm: vm)
        self.monthGrid = MonthCalendarGridView(vm: vm)
        self.agendaList = AgendaListView(vm: vm)
        self.detailView = ItemDetailView(vm: vm)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let itemsObserver { NotificationCenter.default.removeObserver(itemsObserver) }
        if let refreshObserver { NotificationCenter.default.removeObserver(refreshObserver) }
    }

    override func loadView() {
        rootView.wantsLayer = true
        rootView.onImageDropped = { [weak self] img in
            self?.vm.handleImage(img)
        }
        self.view = rootView

        // Permission / Sample Mode Banner
        bannerBox.cornerRadius = 0
        bannerBox.borderWidth = 0
        bannerBox.fillColor = ProntoTheme.amber.withAlphaComponent(0.16)
        bannerBox.setContentHuggingPriority(.required, for: .vertical)
        bannerBox.setContentCompressionResistancePriority(.required, for: .vertical)
        let bannerRow = NSStackView()
        bannerRow.orientation = .horizontal
        bannerRow.spacing = 8
        bannerRow.alignment = .centerY
        bannerRow.translatesAutoresizingMaskIntoConstraints = false
        bannerLabel.stringValue = "Sample schedule · Grant Calendar & Reminders access"
        bannerLabel.font = .systemFont(ofSize: 11, weight: .medium)
        let grantPill = PillButton(title: "Grant", font: .systemFont(ofSize: 11, weight: .semibold), horizontalPadding: 8, verticalPadding: 3)
        grantPill.fillColor = ProntoTheme.amber
        grantPill.textColor = .white
        grantPill.onClick = { [weak self] in self?.grantAccessClicked() }
        bannerRow.addArrangedSubview(bannerLabel)
        bannerRow.addArrangedSubview(NSView())
        bannerRow.addArrangedSubview(grantPill)
        bannerBox.addSubview(bannerRow)
        NSLayoutConstraint.activate([
            bannerRow.topAnchor.constraint(equalTo: bannerBox.topAnchor, constant: 6),
            bannerRow.bottomAnchor.constraint(equalTo: bannerBox.bottomAnchor, constant: -6),
            bannerRow.leadingAnchor.constraint(equalTo: bannerBox.leadingAnchor, constant: 14),
            bannerRow.trailingAnchor.constraint(equalTo: bannerBox.trailingAnchor, constant: -14)
        ])

        // Body Stack (flexes vertically so AgendaList / Detail / Search expand to fill popover height)
        let body = NSStackView()
        body.orientation = .vertical
        body.spacing = 10
        body.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 8, right: 14)
        body.translatesAutoresizingMaskIntoConstraints = false
        body.setContentHuggingPriority(.init(1), for: .vertical)
        body.setContentCompressionResistancePriority(.init(1), for: .vertical)

        body.addArrangedSubview(quickAddBar)
        quickAddBar.widthAnchor.constraint(equalTo: body.widthAnchor, constant: -28).isActive = true

        buildSearchPanel()
        body.addArrangedSubview(searchContainer)
        searchContainer.widthAnchor.constraint(equalTo: body.widthAnchor, constant: -28).isActive = true

        body.addArrangedSubview(monthGrid)
        monthGrid.widthAnchor.constraint(equalTo: body.widthAnchor, constant: -28).isActive = true

        dividerLine.setContentHuggingPriority(.required, for: .vertical)
        dividerLine.setContentCompressionResistancePriority(.required, for: .vertical)
        body.addArrangedSubview(dividerLine)
        dividerLine.widthAnchor.constraint(equalTo: body.widthAnchor, constant: -28).isActive = true

        body.addArrangedSubview(agendaList)
        agendaList.widthAnchor.constraint(equalTo: body.widthAnchor, constant: -28).isActive = true

        body.addArrangedSubview(detailView)
        detailView.widthAnchor.constraint(equalTo: body.widthAnchor, constant: -28).isActive = true

        // Toast bar
        toastWrap.translatesAutoresizingMaskIntoConstraints = false
        toastWrap.setContentHuggingPriority(.required, for: .vertical)
        toastWrap.setContentCompressionResistancePriority(.required, for: .vertical)

        toastBox.cornerRadius = 10
        toastBox.borderWidth = 1
        toastBox.translatesAutoresizingMaskIntoConstraints = false
        let toastRow = NSStackView()
        toastRow.orientation = .horizontal
        toastRow.alignment = .centerY
        toastRow.spacing = 8
        toastRow.translatesAutoresizingMaskIntoConstraints = false
        toastUndoBtn.onClick = { [weak self] in self?.undoClicked() }
        toastRow.addArrangedSubview(toastLabel)
        toastRow.addArrangedSubview(NSView())
        toastRow.addArrangedSubview(toastUndoBtn)
        toastBox.addSubview(toastRow)
        toastWrap.addSubview(toastBox)
        NSLayoutConstraint.activate([
            toastRow.topAnchor.constraint(equalTo: toastBox.topAnchor, constant: 6),
            toastRow.bottomAnchor.constraint(equalTo: toastBox.bottomAnchor, constant: -6),
            toastRow.leadingAnchor.constraint(equalTo: toastBox.leadingAnchor, constant: 10),
            toastRow.trailingAnchor.constraint(equalTo: toastBox.trailingAnchor, constant: -10),
            toastBox.topAnchor.constraint(equalTo: toastWrap.topAnchor),
            toastBox.bottomAnchor.constraint(equalTo: toastWrap.bottomAnchor, constant: -6),
            toastBox.leadingAnchor.constraint(equalTo: toastWrap.leadingAnchor, constant: 14),
            toastBox.trailingAnchor.constraint(equalTo: toastWrap.trailingAnchor, constant: -14)
        ])

        // Footer bar
        let footerRow = buildFooterBar()
        footerRow.setContentHuggingPriority(.required, for: .vertical)
        footerRow.setContentCompressionResistancePriority(.required, for: .vertical)

        // Bottom drag resize handle
        let resizeHandle = ResizeHandleView()
        resizeHandle.onDragStart = { [weak self] in self?.onResizeStart() }
        resizeHandle.onDragDeltaY = { [weak self] dy in self?.onResizeDeltaY(dy) }
        resizeHandle.onDragEnd = { [weak self] in self?.onResizeEnd() }
        resizeHandle.translatesAutoresizingMaskIntoConstraints = false
        resizeHandle.setContentHuggingPriority(.required, for: .vertical)
        resizeHandle.setContentCompressionResistancePriority(.required, for: .vertical)

        // Main stack
        let mainStack = NSStackView(views: [bannerBox, body, toastWrap, footerRow, resizeHandle])
        mainStack.orientation = .vertical
        mainStack.spacing = 0
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        rootView.addSubview(mainStack)
        let autoOverlay = quickAddBar.autocompleteOverlayView
        rootView.addSubview(autoOverlay)

        let wc = rootView.widthAnchor.constraint(equalToConstant: vm.settings.textSize.popoverWidth)
        self.widthConstraint = wc

        NSLayoutConstraint.activate([
            wc,
            mainStack.topAnchor.constraint(equalTo: rootView.topAnchor),
            mainStack.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            mainStack.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            mainStack.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),

            bannerBox.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            body.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            toastWrap.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            footerRow.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            resizeHandle.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            resizeHandle.heightAnchor.constraint(equalToConstant: 12),

            autoOverlay.topAnchor.constraint(equalTo: quickAddBar.cardAnchorView.bottomAnchor, constant: 4),
            autoOverlay.leadingAnchor.constraint(equalTo: quickAddBar.leadingAnchor),
            autoOverlay.trailingAnchor.constraint(equalTo: quickAddBar.trailingAnchor)
        ])

        bindObservers()
        refreshAll()
    }

    private func buildSearchPanel() {
        searchContainer.orientation = .vertical
        searchContainer.spacing = 8
        searchContainer.isHidden = true
        searchContainer.setContentHuggingPriority(.init(1), for: .vertical)
        searchContainer.setContentCompressionResistancePriority(.init(1), for: .vertical)

        searchField.placeholderString = "Search events, reminders, months (December), or year…"
        searchField.bezelStyle = .roundedBezel
        searchField.delegate = self
        searchField.setContentHuggingPriority(.required, for: .vertical)
        searchContainer.addArrangedSubview(searchField)
        searchField.widthAnchor.constraint(equalTo: searchContainer.widthAnchor).isActive = true

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.automaticallyAdjustsContentInsets = false
        scroll.setContentHuggingPriority(.init(1), for: .vertical)
        scroll.setContentCompressionResistancePriority(.init(1), for: .vertical)

        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        searchResultsStack.orientation = .vertical
        searchResultsStack.spacing = 5
        searchResultsStack.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(searchResultsStack)
        scroll.documentView = doc
        searchContainer.addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalTo: searchContainer.widthAnchor).isActive = true
        NSLayoutConstraint.activate([
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            searchResultsStack.topAnchor.constraint(equalTo: doc.topAnchor, constant: 2),
            searchResultsStack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            searchResultsStack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            searchResultsStack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -2)
        ])
    }

    private func buildFooterBar() -> NSView {
        let wrap = NSStackView()
        wrap.orientation = .horizontal
        wrap.alignment = .centerY
        wrap.spacing = 8
        wrap.edgeInsets = NSEdgeInsets(top: 2, left: 14, bottom: 2, right: 14)

        footerCapsule.material = .popover
        footerCapsule.blendingMode = .withinWindow
        footerCapsule.state = .active
        footerCapsule.wantsLayer = true
        footerCapsule.layer?.cornerRadius = 16
        footerCapsule.layer?.borderWidth = 1
        footerCapsule.layer?.masksToBounds = true
        footerCapsule.translatesAutoresizingMaskIntoConstraints = false
        footerCapsule.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let inner = NSStackView()
        inner.orientation = .horizontal
        inner.alignment = .centerY
        inner.spacing = 8
        inner.translatesAutoresizingMaskIntoConstraints = false

        calPill.onClick = { [weak self] in self?.openCalendarClicked() }
        remPill.onClick = { [weak self] in self?.openRemindersClicked() }
        searchPill.onClick = { [weak self] in self?.toggleSearchClicked() }
        groupPill.onClick = { [weak self] in self?.toggleFilterPopover() }

        let sep = NSView()
        sep.wantsLayer = true
        sep.translatesAutoresizingMaskIntoConstraints = false
        sep.widthAnchor.constraint(equalToConstant: 1).isActive = true
        sep.heightAnchor.constraint(equalToConstant: 14).isActive = true
        sep.layer?.backgroundColor = NSColor.separatorColor.cgColor

        inner.addArrangedSubview(calPill)
        inner.addArrangedSubview(remPill)
        inner.addArrangedSubview(searchPill)
        inner.addArrangedSubview(sep)
        inner.addArrangedSubview(groupPill)

        footerCapsule.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.centerYAnchor.constraint(equalTo: footerCapsule.centerYAnchor),
            inner.leadingAnchor.constraint(equalTo: footerCapsule.leadingAnchor, constant: 10),
            inner.trailingAnchor.constraint(equalTo: footerCapsule.trailingAnchor, constant: -10)
        ])

        gearGlass.material = .popover
        gearGlass.blendingMode = .withinWindow
        gearGlass.state = .active
        gearGlass.wantsLayer = true
        gearGlass.layer?.cornerRadius = 16
        gearGlass.layer?.borderWidth = 1
        gearGlass.layer?.masksToBounds = true
        gearGlass.translatesAutoresizingMaskIntoConstraints = false
        gearGlass.widthAnchor.constraint(equalToConstant: 32).isActive = true
        gearGlass.heightAnchor.constraint(equalToConstant: 32).isActive = true

        gearButton.image = NSImage(systemSymbolName: "gearshape.fill", accessibilityDescription: "Settings")
        gearButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        gearButton.isBordered = false
        gearButton.target = self
        gearButton.action = #selector(settingsClicked)
        gearButton.toolTip = "Settings (⌘,)"
        gearButton.translatesAutoresizingMaskIntoConstraints = false
        gearGlass.addSubview(gearButton)
        NSLayoutConstraint.activate([
            gearButton.centerXAnchor.constraint(equalTo: gearGlass.centerXAnchor),
            gearButton.centerYAnchor.constraint(equalTo: gearGlass.centerYAnchor),
            gearButton.widthAnchor.constraint(equalToConstant: 28),
            gearButton.heightAnchor.constraint(equalToConstant: 28)
        ])

        wrap.addArrangedSubview(footerCapsule)
        wrap.addArrangedSubview(NSView())
        wrap.addArrangedSubview(gearGlass)
        return wrap
    }

    private func bindObservers() {
        itemsObserver = NotificationCenter.default.addObserver(
            forName: .prontoItemsChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAll()
            }
        }

        refreshObserver = NotificationCenter.default.addObserver(
            forName: .prontoNeedsRefresh,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAll()
            }
        }
    }

    func focusQuickAdd() {
        quickAddBar.focusMainField()
    }

    func toggleNotesFocus() {
        quickAddBar.toggleNotesFocus()
    }

    func focusSearch() {
        refreshAll()
        view.window?.makeFirstResponder(searchField)
    }

    var isEditingText: Bool {
        if quickAddBar.isEditingText { return true }
        if let fr = view.window?.firstResponder, fr === searchField.currentEditor() { return true }
        return false
    }

    func dismissAutocompleteIfNeeded() -> Bool {
        quickAddBar.dismissAutocompleteIfOpen()
    }

    func refreshAll() {
        widthConstraint?.constant = vm.settings.textSize.popoverWidth
        switch vm.settings.theme {
        case .system: view.window?.appearance = nil
        case .light: view.window?.appearance = NSAppearance(named: .aqua)
        case .dark: view.window?.appearance = NSAppearance(named: .darkAqua)
        }
        rootView.layer?.backgroundColor = ProntoTheme.background(rootView).cgColor
        footerCapsule.layer?.borderColor = ProntoTheme.subtleBorder(rootView).cgColor
        gearGlass.layer?.borderColor = ProntoTheme.subtleBorder(rootView).cgColor
        gearButton.contentTintColor = ProntoTheme.primaryText(rootView)

        bannerBox.isHidden = !vm.eventKit.isSampleMode
        quickAddBar.refresh()

        if vm.isSearchMode {
            searchContainer.isHidden = false
            monthGrid.isHidden = true
            dividerLine.isHidden = true
            agendaList.isHidden = true
            detailView.isHidden = true
            rebuildSearchResults()
        } else if let selected = vm.selectedItem {
            searchContainer.isHidden = true
            monthGrid.isHidden = true
            dividerLine.isHidden = true
            agendaList.isHidden = true
            detailView.isHidden = false
            detailView.refresh(with: selected)
        } else {
            searchContainer.isHidden = true
            monthGrid.isHidden = false
            dividerLine.isHidden = false
            agendaList.isHidden = false
            detailView.isHidden = true
            monthGrid.refresh()
            agendaList.refresh()
        }

        // Toast
        let notice = vm.statusNotice ?? (vm.eventKit.canUndo ? vm.eventKit.undoBannerMessage : nil)
        toastWrap.isHidden = (notice == nil)
        if let notice {
            toastBox.fillColor = ProntoTheme.cardTint(rootView)
            toastBox.borderColor = ProntoTheme.subtleBorder(rootView)
            toastLabel.stringValue = notice
            toastLabel.font = .systemFont(ofSize: 11.5 * vm.settings.textSize.scale, weight: .medium)
            toastLabel.textColor = ProntoTheme.primaryText(rootView)
            toastUndoBtn.isHidden = !vm.eventKit.canUndo
            toastUndoBtn.fillColor = ProntoTheme.accent.withAlphaComponent(0.14)
            toastUndoBtn.hoverColor = ProntoTheme.accent.withAlphaComponent(0.22)
            toastUndoBtn.textColor = ProntoTheme.accent
        }

        // Footer items
        footerCapsule.material = ProntoTheme.reduceTransparency ? .contentBackground : .popover
        footerCapsule.layer?.backgroundColor = ProntoTheme.reduceTransparency ? ProntoTheme.cardBackground(rootView).cgColor : nil
        gearGlass.material = ProntoTheme.reduceTransparency ? .contentBackground : .popover
        gearGlass.layer?.backgroundColor = ProntoTheme.reduceTransparency ? ProntoTheme.cardBackground(rootView).cgColor : nil
        let scale = vm.settings.textSize.scale
        calPill.refreshStyle(scale: scale, active: false)
        remPill.refreshStyle(scale: scale, active: false)
        searchPill.refreshStyle(scale: scale, active: vm.isSearchMode)
        let summary = calendarFilterSummary()
        groupPill.configure(name: summary.label, dotHexes: summary.dotHexes, scale: scale)

        // Repeating event scope prompt ("This Event Only" vs "All Future Events")
        if let prompt = vm.pendingRecurrencePrompt {
            vm.pendingRecurrencePrompt = nil
            let alert = NSAlert()
            alert.messageText = prompt.isDelete
                ? "Delete repeating event “\(prompt.itemTitle)”?"
                : "Change repeating event “\(prompt.itemTitle)”?"
            if prompt.isDelete && prompt.hasAttendees {
                alert.informativeText = "This event has invitees. Do you want to delete only this occurrence, or this and all future occurrences?"
            } else if prompt.isDelete {
                alert.informativeText = "Do you want to delete only this occurrence, or this and all future occurrences?"
            } else {
                alert.informativeText = "Do you want to change only this occurrence, or this and all future occurrences?"
            }
            alert.addButton(withTitle: "This Event Only")
            alert.addButton(withTitle: "All Future Events")
            alert.addButton(withTitle: "Cancel")
            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                prompt.onChoose(.thisEvent)
            } else if response == .alertSecondButtonReturn {
                prompt.onChoose(.futureEvents)
            }
        }

        // Confirm delete alert if pending
        if let item = vm.confirmDeleteItem {
            vm.confirmDeleteItem = nil
            let alert = NSAlert()
            alert.messageText = "Delete “\(item.title)” and notify invitees?"
            alert.informativeText = "This event has invitees. Removing it may send a cancellation notice."
            alert.addButton(withTitle: "Delete")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn {
                Task {
                    await vm.eventKit.deleteItem(item)
                    if vm.selectedItem?.id == item.id {
                        vm.closeItemDetail()
                    }
                    refreshAll()
                }
            }
        }
    }

    private func rebuildSearchResults() {
        searchResultsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let results = vm.searchResults
        if vm.searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            let hint = NSTextField(labelWithString: "Type a keyword, a month like “December”, or a year.")
            hint.textColor = ProntoTheme.secondaryText(rootView)
            searchResultsStack.addArrangedSubview(hint)
            return
        }
        if results.isEmpty {
            let none = NSTextField(labelWithString: "No matching events or reminders")
            none.textColor = ProntoTheme.secondaryText(rootView)
            searchResultsStack.addArrangedSubview(none)
            return
        }
        let df = DateFormatter()
        df.calendar = vm.activeCalendar
        df.timeZone = vm.activeCalendar.timeZone
        df.dateFormat = "EEE d MMM yyyy, h:mm a"

        for (idx, item) in results.enumerated() {
            let card = StyledBoxView()
            card.cornerRadius = 9
            card.borderWidth = 1
            card.fillColor = ProntoTheme.cardBackground(rootView)
            card.borderColor = ProntoTheme.subtleBorder(rootView)

            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 8
            row.translatesAutoresizingMaskIntoConstraints = false

            let textCol = NSStackView()
            textCol.orientation = .vertical
            textCol.alignment = .leading
            textCol.spacing = 2
            let titleLbl = NSTextField(labelWithString: item.title)
            titleLbl.font = .systemFont(ofSize: 12.5, weight: .semibold)
            let dateBtn = NSButton(title: df.string(from: item.startDate), target: self, action: #selector(searchJumpClicked(_:)))
            dateBtn.tag = idx
            dateBtn.isBordered = false
            dateBtn.font = .systemFont(ofSize: 11)
            dateBtn.contentTintColor = ProntoTheme.sky
            textCol.addArrangedSubview(titleLbl)
            textCol.addArrangedSubview(dateBtn)

            let openPill = PillButton(title: "Open", font: .systemFont(ofSize: 11, weight: .semibold), horizontalPadding: 9, verticalPadding: 3.5)
            openPill.fillColor = ProntoTheme.primaryText(rootView).withAlphaComponent(0.08)
            openPill.textColor = ProntoTheme.primaryText(rootView)
            openPill.onClick = { [weak self] in
                guard let self else { return }
                let res = self.vm.searchResults
                guard idx < res.count else { return }
                self.vm.openItem(res[idx])
                self.refreshAll()
            }

            row.addArrangedSubview(textCol)
            row.addArrangedSubview(NSView())
            row.addArrangedSubview(openPill)
            card.addSubview(row)
            NSLayoutConstraint.activate([
                row.topAnchor.constraint(equalTo: card.topAnchor, constant: 7),
                row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -7),
                row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
                row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10)
            ])
            searchResultsStack.addArrangedSubview(card)
            card.widthAnchor.constraint(equalTo: searchResultsStack.widthAnchor).isActive = true
        }
    }

    private func calendarFilterSummary() -> (label: String, dotHexes: [String]) {
        let allSources = vm.eventKit.calendars + vm.eventKit.reminderLists
        if let grp = vm.settings.activeGroup {
            let ids = Set(grp.calendarIds + grp.reminderListIds)
            let colors = allSources.filter { ids.isEmpty || ids.contains($0.id) }.prefix(3).map(\.colorHex)
            return (grp.name, colors.isEmpty ? ["#30D158", "#0A84FF", "#BF5AF2"] : Array(colors))
        }
        let hidden = vm.settings.hiddenCalendarIds
        if hidden.isEmpty || allSources.isEmpty {
            let colors = allSources.prefix(3).map(\.colorHex)
            return ("All", colors.isEmpty ? ["#30D158", "#0A84FF", "#BF5AF2"] : Array(colors))
        }
        let visible = allSources.filter { !hidden.contains($0.id) }
        if visible.count == 1, let only = visible.first {
            return (only.title, [only.colorHex])
        }
        if visible.isEmpty {
            return ("None", ["#8E8E93"])
        }
        return ("\(visible.count) of \(allSources.count)", Array(visible.prefix(3).map(\.colorHex)))
    }

    private func toggleFilterPopover() {
        if let pop = filterPopover, pop.isShown {
            pop.performClose(nil)
            return
        }
        let pop = NSPopover()
        pop.behavior = .transient
        pop.delegate = self
        let vc = CalendarFilterViewController(
            vm: vm,
            onChange: { [weak self] in self?.refreshAll() },
            onManageGroups: { [weak self] in
                self?.filterPopover?.performClose(nil)
                self?.onOpenSettings(1)
            },
            onClose: { [weak self] in
                self?.filterPopover?.performClose(nil)
            }
        )
        pop.contentViewController = vc
        pop.show(relativeTo: groupPill.bounds, of: groupPill, preferredEdge: .maxY)
        filterPopover = pop
    }

    func popoverDidClose(_ notification: Notification) {
        if (notification.object as? NSPopover) === filterPopover {
            filterPopover = nil
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        vm.searchText = searchField.stringValue
        rebuildSearchResults()
    }

    @objc private func searchJumpClicked(_ sender: NSButton) {
        let results = vm.searchResults
        guard sender.tag >= 0 && sender.tag < results.count else { return }
        vm.jumpToDate(results[sender.tag].startDate)
        vm.isSearchMode = false
        refreshAll()
    }

    private func grantAccessClicked() {
        Task {
            _ = await vm.eventKit.requestEventsAccess()
            _ = await vm.eventKit.requestRemindersAccess()
            refreshAll()
        }
    }

    private func undoClicked() {
        Task {
            await vm.eventKit.undoLastAction()
            refreshAll()
        }
    }

    private func openCalendarClicked() { vm.openCalendarApp() }
    private func openRemindersClicked() { vm.openRemindersApp() }

    private func toggleSearchClicked() {
        vm.isSearchMode.toggle()
        if vm.isSearchMode { focusSearch() } else { refreshAll() }
    }

    @objc private func settingsClicked() { onOpenSettings(0) }
}

private final class FooterActionButton: NSView {
    var onClick: (() -> Void)?
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var isHovered = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(symbolName: String, shortcut: String, tooltip: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        self.toolTip = tooltip

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 3.5
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        icon.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: tooltip)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium)
        label.stringValue = shortcut
        label.font = .systemFont(ofSize: 10.5, weight: .medium)

        stack.addArrangedSubview(icon)
        stack.addArrangedSubview(label)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func refreshStyle(scale: CGFloat, active: Bool) {
        icon.contentTintColor = active ? ProntoTheme.accent : ProntoTheme.primaryText(self)
        label.textColor = active ? ProntoTheme.accent : ProntoTheme.secondaryText(self)
        label.font = .systemFont(ofSize: 10.5 * min(scale, 1.12), weight: .medium)
        needsDisplay = true
    }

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
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            ProntoTheme.primaryText(self).withAlphaComponent(0.07).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { toolTip ?? label.stringValue }
    override func accessibilityPerformPress() -> Bool {
        guard let onClick else { return false }
        onClick()
        return true
    }
}

private final class FooterGroupButton: NSView {
    var onClick: (() -> Void)?
    private let label = NSTextField(labelWithString: "All")
    private let dots = NSStackView()
    private var isHovered = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = "Select or deselect calendars, reminders & groups"

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        dots.orientation = .horizontal
        dots.spacing = 2.5

        let chevron = NSImageView(image: NSImage(systemSymbolName: "chevron.up.chevron.down", accessibilityDescription: nil)!)
        chevron.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 8.5, weight: .semibold)
        chevron.contentTintColor = .secondaryLabelColor

        stack.addArrangedSubview(dots)
        stack.addArrangedSubview(label)
        stack.addArrangedSubview(chevron)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(name: String, dotHexes: [String], scale: CGFloat) {
        dots.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for hex in dotHexes.prefix(3) {
            let dot = StyledBoxView()
            dot.cornerRadius = 3
            dot.borderWidth = 0
            dot.fillColor = NSColor(hex: hex)
            dot.translatesAutoresizingMaskIntoConstraints = false
            dot.widthAnchor.constraint(equalToConstant: 6).isActive = true
            dot.heightAnchor.constraint(equalToConstant: 6).isActive = true
            dots.addArrangedSubview(dot)
        }
        label.stringValue = name
        label.font = .systemFont(ofSize: 11.5 * min(scale, 1.12), weight: .semibold)
        label.textColor = ProntoTheme.primaryText(self)
        label.lineBreakMode = .byTruncatingTail
    }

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
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            ProntoTheme.primaryText(self).withAlphaComponent(0.07).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { "Calendar filter: \(label.stringValue)" }
    override func accessibilityHelp() -> String? { toolTip }
    override func accessibilityPerformPress() -> Bool {
        guard let onClick else { return false }
        onClick()
        return true
    }
}

private final class DropReceivingRootView: NSView {
    var onImageDropped: ((NSImage) -> Void)?
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.tiff, .png, .fileURL])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        if let img = NSImage(pasteboard: pb) {
            onImageDropped?(img)
            return true
        }
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
           let url = urls.first,
           let img = NSImage(contentsOf: url) {
            onImageDropped?(img)
            return true
        }
        return false
    }
}

private final class ResizeHandleView: NSView {
    var onDragStart: (() -> Void)?
    var onDragDeltaY: ((CGFloat) -> Void)?
    var onDragEnd: (() -> Void)?
    private var startMouseY: CGFloat?

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeUpDown)
    }

    override func draw(_ dirtyRect: NSRect) {
        let pill = NSBezierPath(
            roundedRect: NSRect(x: (bounds.width - 36) * 0.5, y: 4, width: 36, height: 3.5),
            xRadius: 1.75,
            yRadius: 1.75
        )
        ProntoTheme.secondaryText(self).withAlphaComponent(0.30).setFill()
        pill.fill()
    }

    override func mouseDown(with event: NSEvent) {
        startMouseY = NSEvent.mouseLocation.y
        onDragStart?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startMouseY else { return }
        // Dragging downward decreases screen Y in Cocoa -> positive total growth
        let totalDeltaY = startMouseY - NSEvent.mouseLocation.y
        onDragDeltaY?(totalDeltaY)
    }

    override func mouseUp(with event: NSEvent) {
        startMouseY = nil
        onDragEnd?()
    }
}

@MainActor
private final class CalendarFilterViewController: NSViewController {
    private let vm: PopoverViewModel
    private let onChange: () -> Void
    private let onManageGroups: () -> Void
    private let onClose: () -> Void

    private var sourceRows: [(id: String, isEvent: Bool, row: FilterSourceRow)] = []
    private var groupButtons: [(id: UUID, button: PillButton)] = []
    private var specialDaysButton: NSButton?
    private var birthdaysButton: NSButton?

    init(
        vm: PopoverViewModel,
        onChange: @escaping () -> Void,
        onManageGroups: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.vm = vm
        self.onChange = onChange
        self.onManageGroups = onManageGroups
        self.onClose = onClose
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var allCalendarIds: [String] { vm.eventKit.calendars.map(\.id) }
    private var allReminderListIds: [String] { vm.eventKit.reminderLists.map(\.id) }

    override func loadView() {
        let root = FlippedView()
        let contentStack = NSStackView()
        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = 8
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(contentStack)

        // Header bar with All / None quick buttons
        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 6
        let titleLbl = NSTextField(labelWithString: "Calendars & Lists")
        titleLbl.font = .systemFont(ofSize: 12, weight: .bold)

        let allBtn = PillButton(title: "All", font: .systemFont(ofSize: 10.5, weight: .semibold), horizontalPadding: 8, verticalPadding: 3)
        allBtn.onClick = { [weak self] in self?.selectAll() }

        let noneBtn = PillButton(title: "None", font: .systemFont(ofSize: 10.5, weight: .semibold), horizontalPadding: 8, verticalPadding: 3)
        noneBtn.onClick = { [weak self] in self?.selectNone() }

        header.addArrangedSubview(titleLbl)
        header.addArrangedSubview(NSView())
        header.addArrangedSubview(allBtn)
        header.addArrangedSubview(noneBtn)
        contentStack.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        // Optional Calendar Groups quick pills
        if !vm.settings.calendarGroups.isEmpty {
            let groupRow = NSStackView()
            groupRow.orientation = .horizontal
            groupRow.alignment = .centerY
            groupRow.spacing = 5
            let gLabel = NSTextField(labelWithString: "Groups")
            gLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
            gLabel.textColor = .secondaryLabelColor
            groupRow.addArrangedSubview(gLabel)

            let pillsScroll = NSScrollView()
            pillsScroll.drawsBackground = false
            pillsScroll.borderType = .noBorder
            pillsScroll.hasHorizontalScroller = false
            pillsScroll.translatesAutoresizingMaskIntoConstraints = false
            let pillsDoc = NSStackView()
            pillsDoc.orientation = .horizontal
            pillsDoc.spacing = 5
            pillsDoc.translatesAutoresizingMaskIntoConstraints = false
            for grp in vm.settings.calendarGroups {
                let caption = grp.shortcutDigit.map { "\(grp.name) ⌘\($0)" } ?? grp.name
                let btn = PillButton(title: caption, font: .systemFont(ofSize: 10.5, weight: .semibold), horizontalPadding: 8, verticalPadding: 3)
                btn.onClick = { [weak self] in self?.toggleGroup(grp.id) }
                pillsDoc.addArrangedSubview(btn)
                groupButtons.append((grp.id, btn))
            }
            pillsScroll.documentView = pillsDoc
            pillsScroll.heightAnchor.constraint(equalToConstant: 24).isActive = true
            NSLayoutConstraint.activate([
                pillsDoc.topAnchor.constraint(equalTo: pillsScroll.contentView.topAnchor),
                pillsDoc.bottomAnchor.constraint(equalTo: pillsScroll.contentView.bottomAnchor),
                pillsDoc.leadingAnchor.constraint(equalTo: pillsScroll.contentView.leadingAnchor)
            ])
            groupRow.addArrangedSubview(pillsScroll)
            contentStack.addArrangedSubview(groupRow)
            groupRow.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
        }

        // Scrollable sources checklist
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        let listStack = NSStackView()
        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 4
        listStack.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(listStack)
        scroll.documentView = doc

        NSLayoutConstraint.activate([
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            listStack.topAnchor.constraint(equalTo: doc.topAnchor, constant: 2),
            listStack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            listStack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -2)
        ])

        if !vm.eventKit.calendars.isEmpty {
            listStack.addArrangedSubview(makeSectionHeader("Calendars"))
            for cal in vm.eventKit.calendars {
                let row = makeSourceRow(cal, isEvent: true)
                listStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
                sourceRows.append((cal.id, true, row))
            }
        }

        if !vm.eventKit.reminderLists.isEmpty {
            listStack.addArrangedSubview(makeSectionHeader("Reminder Lists", topGap: vm.eventKit.calendars.isEmpty ? 0 : 6))
            for list in vm.eventKit.reminderLists {
                let row = makeSourceRow(list, isEvent: false)
                listStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
                sourceRows.append((list.id, false, row))
            }
        }

        listStack.addArrangedSubview(makeSectionHeader("Other", topGap: 6))
        let specialCb = NSButton(checkboxWithTitle: "Special Days (solstices, DST)", target: self, action: #selector(extraToggled(_:)))
        specialCb.font = .systemFont(ofSize: 11.5)
        specialDaysButton = specialCb
        listStack.addArrangedSubview(specialCb)

        let hasBuiltInBirthday = vm.eventKit.calendars.contains {
            $0.title.caseInsensitiveCompare("Birthdays") == .orderedSame
        }
        if !hasBuiltInBirthday {
            let bdayCb = NSButton(checkboxWithTitle: "Birthdays (from Contacts)", target: self, action: #selector(extraToggled(_:)))
            bdayCb.font = .systemFont(ofSize: 11.5)
            birthdaysButton = bdayCb
            listStack.addArrangedSubview(bdayCb)
        }

        // Compute compact content height capped at 260pt so small lists fit tightly and large lists scroll
        doc.layoutSubtreeIfNeeded()
        let naturalHeight = listStack.fittingSize.height + 6
        let scrollHeight = min(max(naturalHeight, 72), 260)
        scroll.heightAnchor.constraint(equalToConstant: scrollHeight).isActive = true

        contentStack.addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        let div = HairlineDivider()
        contentStack.addArrangedSubview(div)
        div.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        let footer = NSStackView()
        footer.orientation = .horizontal
        footer.alignment = .centerY
        let manageBtn = NSButton(title: "Manage Groups…", target: self, action: #selector(manageClicked))
        manageBtn.bezelStyle = .rounded
        manageBtn.controlSize = .small
        let doneBtn = PillButton(title: "Done", font: .systemFont(ofSize: 11, weight: .semibold), horizontalPadding: 10, verticalPadding: 3)
        doneBtn.fillColor = ProntoTheme.accent
        doneBtn.textColor = .white
        doneBtn.onClick = { [weak self] in self?.onClose() }
        footer.addArrangedSubview(manageBtn)
        footer.addArrangedSubview(NSView())
        footer.addArrangedSubview(doneBtn)
        contentStack.addArrangedSubview(footer)
        footer.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: 276),
            contentStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            contentStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            contentStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            contentStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10)
        ])

        syncControlStates()
        self.view = root
    }

    private func makeSectionHeader(_ title: String, topGap: CGFloat = 0) -> NSView {
        let lbl = NSTextField(labelWithString: title)
        lbl.font = .systemFont(ofSize: 10.5, weight: .semibold)
        lbl.textColor = .secondaryLabelColor
        guard topGap > 0 else { return lbl }
        let wrap = FlippedView()
        wrap.translatesAutoresizingMaskIntoConstraints = false
        lbl.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(lbl)
        NSLayoutConstraint.activate([
            lbl.topAnchor.constraint(equalTo: wrap.topAnchor, constant: topGap),
            lbl.bottomAnchor.constraint(equalTo: wrap.bottomAnchor),
            lbl.leadingAnchor.constraint(equalTo: wrap.leadingAnchor),
            lbl.trailingAnchor.constraint(equalTo: wrap.trailingAnchor)
        ])
        return wrap
    }

    private func makeSourceRow(_ info: CalendarSourceInfo, isEvent: Bool) -> FilterSourceRow {
        FilterSourceRow(
            info: info,
            onToggle: { [weak self] visible in
                guard let self else { return }
                self.vm.settings.setSourceVisible(
                    id: info.id,
                    visible: visible,
                    allCalendarIds: self.allCalendarIds,
                    allReminderListIds: self.allReminderListIds
                )
                self.syncControlStates()
                self.onChange()
            },
            onOnly: { [weak self] in
                guard let self else { return }
                self.vm.settings.isolateSource(
                    id: info.id,
                    allCalendarIds: self.allCalendarIds,
                    allReminderListIds: self.allReminderListIds
                )
                self.syncControlStates()
                self.onChange()
            }
        )
    }

    private func syncControlStates() {
        for entry in sourceRows {
            let visible = vm.settings.isSourceVisible(id: entry.id, isEvent: entry.isEvent)
            entry.row.setChecked(visible)
        }
        specialDaysButton?.state = vm.settings.showSpecialDays ? .on : .off
        birthdaysButton?.state = vm.settings.showBirthdays ? .on : .off
        for (gid, btn) in groupButtons {
            let active = (vm.settings.activeGroupId == gid)
            btn.fillColor = active ? ProntoTheme.accent : ProntoTheme.primaryText(view).withAlphaComponent(0.08)
            btn.textColor = active ? .white : ProntoTheme.primaryText(view)
        }
    }

    private func selectAll() {
        let neededRefresh = !vm.settings.showSpecialDays || !vm.settings.showBirthdays
        vm.settings.showAllSources()
        vm.settings.showSpecialDays = true
        vm.settings.showBirthdays = true
        syncControlStates()
        onChange()
        if neededRefresh {
            refreshEventKitAsync()
        }
    }

    private func selectNone() {
        vm.settings.hideAllSources(allCalendarIds: allCalendarIds, allReminderListIds: allReminderListIds)
        vm.settings.showSpecialDays = false
        vm.settings.showBirthdays = false
        syncControlStates()
        onChange()
    }

    private func toggleGroup(_ id: UUID) {
        if vm.settings.activeGroupId == id {
            vm.settings.activeGroupId = nil
        } else {
            vm.settings.activeGroupId = id
        }
        syncControlStates()
        onChange()
    }

    @objc private func extraToggled(_ sender: NSButton) {
        var needsRefresh = false
        if sender === specialDaysButton {
            let next = (sender.state == .on)
            vm.settings.showSpecialDays = next
            needsRefresh = next
        } else if sender === birthdaysButton {
            let next = (sender.state == .on)
            vm.settings.showBirthdays = next
            needsRefresh = next
        }
        syncControlStates()
        onChange()
        if needsRefresh {
            refreshEventKitAsync()
        }
    }

    private func refreshEventKitAsync() {
        Task { [weak self] in
            guard let self else { return }
            await self.vm.eventKit.refresh(anchorMonth: self.vm.displayedMonth)
            self.onChange()
        }
    }

    @objc private func manageClicked() {
        onManageGroups()
    }
}

private final class FilterSourceRow: NSView {
    private let checkbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let dot = StyledBoxView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let onlyButton = PillButton(title: "Only", font: .systemFont(ofSize: 9.5, weight: .semibold), horizontalPadding: 6, verticalPadding: 1.5)
    private let onToggle: (Bool) -> Void
    private var isHovered = false {
        didSet {
            onlyButton.alphaValue = isHovered ? 1.0 : 0.45
            needsDisplay = true
        }
    }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(info: CalendarSourceInfo, onToggle: @escaping (Bool) -> Void, onOnly: @escaping () -> Void) {
        self.onToggle = onToggle
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = "\(info.title) (\(info.accountTitle))"

        checkbox.target = self
        checkbox.action = #selector(checkboxChanged)
        checkbox.controlSize = .small
        checkbox.setContentHuggingPriority(.required, for: .horizontal)

        dot.cornerRadius = 4
        dot.borderWidth = 0
        dot.fillColor = NSColor(hex: info.colorHex)
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 8).isActive = true

        titleLabel.stringValue = info.title
        titleLabel.font = .systemFont(ofSize: 11.5)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        onlyButton.alphaValue = 0.45
        onlyButton.onClick = onOnly

        let stack = NSStackView(views: [checkbox, dot, titleLabel, NSView(), onlyButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func setChecked(_ checked: Bool) {
        checkbox.state = checked ? .on : .off
    }

    @objc private func checkboxChanged() {
        onToggle(checkbox.state == .on)
    }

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
        let pt = convert(event.locationInWindow, from: nil)
        let onlyRect = onlyButton.convert(onlyButton.bounds, to: self)
        guard bounds.contains(pt), !onlyRect.contains(pt) else { return }
        let next = (checkbox.state != .on)
        checkbox.state = next ? .on : .off
        onToggle(next)
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            ProntoTheme.primaryText(self).withAlphaComponent(0.06).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
    }
}
