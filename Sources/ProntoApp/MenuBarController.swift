import AppKit
import Darwin
import ProntoCore

private final class StatusButtonDropView: NSView {
    var onImageDropped: ((NSImage) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.tiff, .png, .fileURL])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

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

    override func hitTest(_ point: NSPoint) -> NSView? {
        return nil
    }
}

@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let settings = AppSettings.shared
    private let contacts = ContactsService()
    private lazy var eventKit = EventKitManager(contactsService: contacts, settings: settings)
    private lazy var viewModel = PopoverViewModel(eventKit: eventKit, contacts: contacts, settings: settings)
    private let hotkeys = HotkeyManager()

    private var statusItem: NSStatusItem!
    private var popover: NSPopover?
    private var popoverVC: PopoverViewController?
    private var settingsWindowController: SettingsWindowController?
    private var timer: Timer?
    private var itemsObserver: NSObjectProtocol?
    private var settingsObserver: NSObjectProtocol?
    private var localKeyMonitor: Any?
    private var resizeStartHeight: CGFloat?

    override init() {
        super.init()
        setupStatusItem()
        setupBindings()
        setupHotkeys()

        Task {
            await eventKit.bootstrap()
            updateMenuBarLabel()
        }

        UpdateManager.shared.configureAutoCheck(enabled: settings.autoCheckForUpdates)

        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateMenuBarLabel()
            }
        }
    }

    deinit {
        if let itemsObserver { NotificationCenter.default.removeObserver(itemsObserver) }
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(statusButtonClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageLeading

        let dropOverlay = StatusButtonDropView(frame: button.bounds)
        dropOverlay.autoresizingMask = [.width, .height]
        dropOverlay.onImageDropped = { [weak self] image in
            self?.showPopover()
            self?.viewModel.handleImage(image)
        }
        button.addSubview(dropOverlay)

        updateMenuBarLabel()
    }

    private func ensurePopover() -> (NSPopover, PopoverViewController) {
        if let popover, let popoverVC {
            return (popover, popoverVC)
        }
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self

        let vc = PopoverViewController(
            vm: viewModel,
            onOpenSettings: { [weak self] tabIdx in self?.openSettings(tabIndex: tabIdx) },
            onResizeStart: { [weak self] in
                guard let self else { return }
                self.resizeStartHeight = self.settings.popoverHeight
                self.popover?.animates = false
            },
            onResizeDeltaY: { [weak self] totalDelta in
                guard let self, let startH = self.resizeStartHeight else { return }
                let clamped = min(880, max(460, round(startH + totalDelta)))
                if self.settings.popoverHeight != clamped {
                    self.settings.popoverHeight = clamped
                    let size = NSSize(width: self.settings.textSize.popoverWidth, height: clamped)
                    self.popover?.contentSize = size
                    self.popoverVC?.preferredContentSize = size
                }
            },
            onResizeEnd: { [weak self] in
                self?.resizeStartHeight = nil
                self?.popover?.animates = true
            }
        )
        let size = NSSize(width: settings.textSize.popoverWidth, height: settings.popoverHeight)
        vc.preferredContentSize = size
        pop.contentViewController = vc
        pop.contentSize = size
        self.popover = pop
        self.popoverVC = vc
        return (pop, vc)
    }

    private func setupBindings() {
        itemsObserver = NotificationCenter.default.addObserver(
            forName: .prontoItemsChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateMenuBarLabel()
            }
        }

        settingsObserver = NotificationCenter.default.addObserver(
            forName: .prontoSettingsChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let size = NSSize(width: self.settings.textSize.popoverWidth, height: self.settings.popoverHeight)
                self.popover?.contentSize = size
                self.popoverVC?.preferredContentSize = size
                self.updateMenuBarLabel()
            }
        }
    }

    private func setupHotkeys() {
        hotkeys.onTogglePopover = { [weak self] in
            self?.togglePopover()
        }
        hotkeys.onJoinMeeting = { [weak self] in
            self?.viewModel.joinMeeting()
        }
        hotkeys.registerDefaults(enableGlobalJoin: settings.globalJoinShortcutEnabled)
    }

    @objc private func statusButtonClicked(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Open Pronto (⌥⌘N)", action: #selector(menuOpenPopover), keyEquivalent: ""))
        if let joinable = eventKit.nextJoinableMeeting(), let meeting = joinable.meetingLink {
            menu.addItem(NSMenuItem(title: "\(meeting.buttonTitle): \(joinable.title)", action: #selector(menuJoinMeeting), keyEquivalent: ""))
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Refresh Calendars", action: #selector(menuRefresh), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Check for Updates…", action: #selector(menuCheckForUpdates), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Settings…", action: #selector(menuOpenSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Pronto", action: #selector(menuQuit), keyEquivalent: "q"))

        for item in menu.items where item.action != nil {
            item.target = self
        }
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuOpenPopover() { showPopover() }
    @objc private func menuJoinMeeting() { viewModel.joinMeeting() }
    @objc private func menuRefresh() { Task { await eventKit.refresh(anchorMonth: viewModel.displayedMonth) } }
    @objc private func menuCheckForUpdates() { Task { await UpdateManager.shared.checkForUpdates(userInitiated: true) } }
    @objc private func menuOpenSettings() { openSettings(tabIndex: 0) }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    func togglePopover() {
        if popover?.isShown == true {
            popover?.performClose(nil)
        } else {
            showPopover()
        }
    }

    func showPopover() {
        guard let button = statusItem.button else { return }
        eventKit.isPopoverExpanded = true
        let (pop, vc) = ensurePopover()
        let size = NSSize(width: settings.textSize.popoverWidth, height: settings.popoverHeight)
        vc.preferredContentSize = size
        pop.contentSize = size
        NSApp.activate(ignoringOtherApps: true)
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        vc.refreshAll()
        vc.focusQuickAdd()
        installLocalKeyMonitor()

        Task {
            await eventKit.refresh(anchorMonth: viewModel.displayedMonth)
            popoverVC?.refreshAll()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        removeLocalKeyMonitor()
        viewModel.highlightedAgendaIndex = nil
        // Tear down view hierarchy & backing stores when idle so memory drops while closed
        popover?.contentViewController = nil
        popoverVC = nil
        popover = nil
        eventKit.trimToMenuBarWindow()
        malloc_zone_pressure_relief(nil, 0)
    }

    func openSettings(tabIndex: Int = 0) {
        if popover?.isShown == true {
            popover?.performClose(nil)
        }
        if settingsWindowController == nil {
            let wc = SettingsWindowController(
                settings: settings,
                eventKit: eventKit,
                contacts: contacts,
                onHotkeysChanged: { [weak self] in
                    guard let self else { return }
                    self.hotkeys.registerDefaults(enableGlobalJoin: self.settings.globalJoinShortcutEnabled)
                }
            )
            wc.onWindowClosed = { [weak self] in
                self?.settingsWindowController = nil
            }
            settingsWindowController = wc
            wc.selectTab(index: tabIndex)
            Task {
                eventKit.isPopoverExpanded = true
                await eventKit.refresh(anchorMonth: viewModel.displayedMonth)
                wc.reloadAll()
            }
        } else {
            settingsWindowController?.selectTab(index: tabIndex)
            settingsWindowController?.reloadAll()
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Menu Bar Icon & Countdown Rendering

    private func updateMenuBarLabel() {
        guard let button = statusItem.button else { return }
        let now = Date()
        let next = eventKit.nextEventForMenuBar(now: now)
        button.image = renderStatusIcon(next: next, now: now)

        switch settings.menuBarMode {
        case .iconOnly:
            button.title = ""
        case .iconAndCountdown:
            if let next {
                button.title = " \(formatCountdown(for: next.item, isOngoing: next.isOngoing, now: now))"
            } else {
                button.title = ""
            }
        case .iconAndTitleCountdown:
            if let next {
                let cd = formatCountdown(for: next.item, isOngoing: next.isOngoing, now: now)
                let shortTitle = next.item.title.count > 18
                    ? String(next.item.title.prefix(17)) + "…"
                    : next.item.title
                button.title = next.isOngoing ? " \(shortTitle) · \(cd)" : " \(shortTitle) in \(cd)"
            } else {
                button.title = ""
            }
        }
    }

    private func formatCountdown(for item: CalendarItem, isOngoing: Bool, now: Date) -> String {
        let target = isOngoing ? item.endDate : item.startDate
        let mins = max(1, Int(ceil(target.timeIntervalSince(now) / 60.0)))
        if mins < 60 {
            return isOngoing ? "\(mins)m left" : "\(mins)m"
        }
        let h = mins / 60
        let m = mins % 60
        if m == 0 { return isOngoing ? "\(h)h left" : "\(h)h" }
        return isOngoing ? "\(h)h \(m)m left" : "\(h)h \(m)m"
    }

    private func renderStatusIcon(next: (item: CalendarItem, isOngoing: Bool)?, now: Date) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius: CGFloat = 6.8

            let ring = NSBezierPath(ovalIn: NSRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            ))
            NSColor.labelColor.withAlphaComponent(0.28).setStroke()
            ring.lineWidth = 1.6
            ring.stroke()

            if let next {
                var fraction: CGFloat = 0
                if next.isOngoing {
                    let total = max(60, next.item.endDate.timeIntervalSince(next.item.startDate))
                    fraction = CGFloat(max(0.05, min(1.0, next.item.endDate.timeIntervalSince(now) / total)))
                } else {
                    let delta = next.item.startDate.timeIntervalSince(now)
                    if delta <= 3600 && delta > 0 {
                        fraction = CGFloat(1.0 - (delta / 3600.0))
                    }
                }
                if fraction > 0 {
                    let arc = NSBezierPath()
                    arc.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - 360 * fraction, clockwise: true)
                    NSColor.labelColor.setStroke()
                    arc.lineWidth = 1.8
                    arc.lineCapStyle = .round
                    arc.stroke()
                }
            }

            let dot = NSBezierPath(ovalIn: NSRect(x: center.x - 2.3, y: center.y - 2.3, width: 4.6, height: 4.6))
            NSColor.labelColor.setFill()
            dot.fill()
            return true
        }
        img.isTemplate = true
        return img
    }

    // MARK: - Local Keyboard Shortcuts inside Popover

    private func installLocalKeyMonitor() {
        removeLocalKeyMonitor()
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popover?.isShown == true else { return event }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            if event.keyCode == 53 && mods.isEmpty {
                if self.popoverVC?.dismissAutocompleteIfNeeded() == true {
                    return nil
                }
                if self.viewModel.selectedItem != nil {
                    self.viewModel.closeItemDetail()
                    self.popoverVC?.refreshAll()
                    return nil
                }
                if self.viewModel.isSearchMode {
                    self.viewModel.isSearchMode = false
                    self.viewModel.searchText = ""
                    self.popoverVC?.refreshAll()
                    return nil
                }
                self.popover?.performClose(nil)
                return nil
            }

            if mods == .command {
                switch chars {
                case "f":
                    self.viewModel.isSearchMode.toggle()
                    if self.viewModel.isSearchMode {
                        self.popoverVC?.focusSearch()
                    } else {
                        self.popoverVC?.refreshAll()
                    }
                    return nil
                case "t":
                    self.viewModel.goToToday()
                    self.popoverVC?.refreshAll()
                    return nil
                case "0":
                    self.viewModel.openCalendarApp()
                    return nil
                case "r":
                    self.viewModel.openRemindersApp()
                    return nil
                case "j":
                    self.viewModel.joinMeeting()
                    return nil
                case "d":
                    self.viewModel.duplicateActiveItem()
                    return nil
                case "i":
                    self.viewModel.toggleAllInvitesShortcut()
                    self.popoverVC?.refreshAll()
                    return nil
                case "z":
                    Task {
                        await self.eventKit.undoLastAction()
                        self.popoverVC?.refreshAll()
                    }
                    return nil
                case "+", "=":
                    self.settings.stepTextSize(delta: 1)
                    self.popoverVC?.refreshAll()
                    return nil
                case "-":
                    self.settings.stepTextSize(delta: -1)
                    self.popoverVC?.refreshAll()
                    return nil
                case ",":
                    self.openSettings()
                    return nil
                case "v":
                    if self.viewModel.handlePasteImageIfPresent() {
                        self.popoverVC?.refreshAll()
                        return nil
                    }
                case "1", "2", "3", "4", "5", "6", "7", "8", "9":
                    if let digit = Int(chars) {
                        self.settings.selectGroup(byShortcutDigit: digit)
                        self.popoverVC?.refreshAll()
                        return nil
                    }
                default:
                    break
                }
            }

            if mods == .command && event.keyCode == 51 {
                self.viewModel.deleteActiveItem()
                return nil
            }

            if mods == .option && self.viewModel.selectedItem == nil && !self.viewModel.isSearchMode {
                if event.keyCode == 126 {
                    self.viewModel.moveHighlightedAgenda(by: -1)
                    return nil
                }
                if event.keyCode == 125 {
                    self.viewModel.moveHighlightedAgenda(by: 1)
                    return nil
                }
            }

            if mods.isEmpty && !(self.popoverVC?.isEditingText ?? false) {
                if event.keyCode == 36 && self.viewModel.highlightedAgendaIndex != nil {
                    self.viewModel.openHighlightedAgendaItem()
                    return nil
                }
                if event.keyCode == 49 && self.viewModel.highlightedAgendaIndex != nil {
                    self.viewModel.toggleHighlightedReminder()
                    return nil
                }
                if event.keyCode == 51 && self.viewModel.activeAgendaItem != nil {
                    self.viewModel.deleteActiveItem()
                    return nil
                }
            }

            if mods.isEmpty && self.viewModel.quickAddText.isEmpty && self.viewModel.selectedItem == nil && !self.viewModel.isSearchMode {
                switch event.keyCode {
                case 123:
                    self.viewModel.highlightedAgendaIndex = nil
                    self.viewModel.navigateDay(by: -1)
                    self.popoverVC?.refreshAll()
                    return nil
                case 124:
                    self.viewModel.highlightedAgendaIndex = nil
                    self.viewModel.navigateDay(by: 1)
                    self.popoverVC?.refreshAll()
                    return nil
                case 126:
                    self.viewModel.highlightedAgendaIndex = nil
                    self.viewModel.navigateDay(by: -7)
                    self.popoverVC?.refreshAll()
                    return nil
                case 125:
                    self.viewModel.highlightedAgendaIndex = nil
                    self.viewModel.navigateDay(by: 7)
                    self.popoverVC?.refreshAll()
                    return nil
                default:
                    break
                }
            }

            return event
        }
    }

    private func removeLocalKeyMonitor() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }
}
