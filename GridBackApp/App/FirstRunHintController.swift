import AppKit
import Combine
import GridBackCore
import os

/// The first-run shortcut tip.
///
/// A popover hangs from the menu bar icon. When that icon is hidden, the same
/// note is a small window in the centre of the screen. A desktop change shows
/// the popover again, because that window cannot move with the desktop. The
/// centred window is ours, so it can sit on every desktop. The saved flag stays
/// unset until the person closes the tip. There is no timer and no polling.
final class FirstRunHintController: NSObject, NSWindowDelegate {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let panel: NSPanel
    private let page = FirstRunHintPage()
    private var model: GridBackModel?
    private var changes: AnyCancellable?
    private var content = FirstRunHint.content(variant: .welcome, shortcutDisplay: "")
    private var askedForRecorder = false
    private var recording = false
    private var pending: ShortcutChord?
    private var note: String?
    private var noteIsWarning = false
    private var dismissed = false
    private var spaceObserver: NSObjectProtocol?
    private var visibilityObservation: NSKeyValueObservation?
    private var observedWindow: NSWindow?
    private var moveObserver: NSObjectProtocol?
    private var resizeObserver: NSObjectProtocol?
    private let log = Logger(subsystem: "com.jimmythefallony.GridBack", category: "hint")

    init(statusItem: NSStatusItem) {
        self.statusItem = statusItem
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 180),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: true
        )
        super.init()
        panel.title = String(localized: "GridBack")
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isFloatingPanel = true
        // The popover is closed and shown again on a desktop change. This window
        // can stay where it is, on every desktop, until the person closes it.
        panel.collectionBehavior = [.canJoinAllSpaces]
        panel.delegate = self
        popover.behavior = .applicationDefined
        popover.animates = true
        page.onSecondary = { [weak self] in self?.performSecondary() }
        page.onPrimary = { [weak self] in self?.performPrimary() }
        _ = page.view
    }

    deinit {
        panel.delegate = nil
        stopWatchingSpaces()
        stopWatchingAnchor()
    }

    /// Shows the tip. A hidden icon uses the centred window. Neither path writes the flag.
    func show(model: GridBackModel) {
        guard !dismissed, !isShowing else { return }
        self.model = model
        changes = model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.reload() }
        }
        watchSpaces()
        startWatchingAnchor()
        reload()
        if iconIsHidden() {
            showWindow()
            log.info("First-run hint shown in a centred window")
        } else {
            showPopover(animated: true)
            log.info("First-run hint shown")
        }
        if recording {
            activateForTyping()
        }
    }

    /// Close the tip if it is on screen. The shortcut handler opens the grid after this.
    func dismissIfShowing() {
        guard isShowing else { return }
        finish()
    }

    func consume(_ event: NSEvent) -> Bool {
        guard isShowing else { return false }
        let plain = event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
        if recording {
            // Return is the Save button once a shortcut has been typed. The recorder
            // would otherwise treat a bare Return as a rejected shortcut.
            let isReturn = event.keyCode == SearchKeyRouting.returnKeyCode
                || event.keyCode == SearchKeyRouting.keypadEnterKeyCode
            if plain, isReturn, isKeySurface, content.primaryAction == .saveShortcut, pending != nil {
                performPrimary()
                return true
            }
            return ShortcutRecorder(
                isRecording: { [weak self] in self?.recording == true },
                surfaceIsKey: { [weak self] in self?.isKeySurface == true },
                onCancel: { [weak self] in self?.cancelRecording() },
                onAdopt: { [weak self] chord in self?.adopt(chord) },
                onReject: { [weak self] rejection in self?.reject(rejection) }
            ).consume(event)
        }
        guard plain, event.keyCode == SearchKeyRouting.escapeKeyCode, isKeySurface else { return false }
        finish()
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        finish()
        return false
    }

    private var isShowing: Bool {
        popover.isShown || panel.isVisible
    }

    private var isKeySurface: Bool {
        if popover.isShown {
            return page.view.window?.isKeyWindow == true
        }
        return panel.isKeyWindow
    }

    private var currentVariant: FirstRunHint.Variant {
        guard let model else { return .welcome }
        return FirstRunHint.variant(
            registrationStatus: model.hotkeyRegistrationStatus,
            voiceOverEnabled: model.voiceOverEnabled,
            usesControlAndOption: model.shortcut.usesControlAndOption
        )
    }

    private func reload() {
        guard !dismissed, let model else { return }
        switch FirstRunHint.recorder(for: currentVariant) {
        case .untilSaved:
            recording = true
        case .onRequest:
            recording = askedForRecorder
        }
        content = FirstRunHint.content(
            variant: currentVariant,
            shortcutDisplay: model.shortcut.displayString
        )
        let prompt = displayNote()
        page.render(
            content,
            note: prompt.text,
            warning: prompt.warning,
            secondaryEnabled: buttonEnabled(content.secondaryAction),
            primaryEnabled: buttonEnabled(content.primaryAction)
        )
        updateSize()
    }

    private func displayNote() -> (text: String?, warning: Bool) {
        if let note { return (note, noteIsWarning) }
        if let pending { return (pending.displayString, false) }
        if recording { return ("Press a shortcut. Escape cancels.", false) }
        return (nil, false)
    }

    private func buttonEnabled(_ action: FirstRunHint.ButtonAction) -> Bool {
        switch action {
        case .dismiss:
            return true
        case .revealRecorder:
            return !recording
        case .saveShortcut:
            return pending != nil
        }
    }

    private func performSecondary() {
        perform(content.secondaryAction)
    }

    private func performPrimary() {
        perform(content.primaryAction)
    }

    private func perform(_ action: FirstRunHint.ButtonAction) {
        switch action {
        case .dismiss:
            finish()
        case .revealRecorder:
            revealRecorder()
        case .saveShortcut:
            guard let pending else { return }
            commit(pending)
        }
    }

    private func revealRecorder() {
        askedForRecorder = true
        recording = true
        note = nil
        noteIsWarning = false
        reload()
        activateForTyping()
    }

    private func adopt(_ chord: ShortcutChord) {
        note = nil
        noteIsWarning = false
        switch FirstRunHint.recorder(for: currentVariant) {
        case .untilSaved:
            pending = chord
            reload()
        case .onRequest:
            commit(chord)
        }
    }

    private func commit(_ chord: ShortcutChord) {
        guard let model else { return }
        model.tryAdoptShortcut(chord)
        let registered = model.hotkeyRegistrationStatus.map { !ShortcutNotices.registrationFailed($0) } ?? false
        if model.shortcut == chord, registered {
            pending = nil
            askedForRecorder = false
            note = nil
            noteIsWarning = false
        } else {
            note = model.shortcutStatus
            noteIsWarning = true
        }
        reload()
    }

    private func cancelRecording() {
        pending = nil
        note = nil
        noteIsWarning = false
        if FirstRunHint.recorder(for: currentVariant) == .onRequest {
            askedForRecorder = false
        }
        reload()
    }

    private func reject(_ rejection: ShortcutRejection) {
        switch rejection {
        case .needsModifier:
            note = "Include Control, Option, or Command."
        case .modifierKeyOnly:
            note = "Press a letter, number, or function key together with Control, Option, or Command."
        }
        noteIsWarning = true
        reload()
    }

    /// Done, Later, Escape, the window's close button, or the shortcut.
    /// This is the only path that writes the flag. A desktop change does not.
    private func finish() {
        let step = FirstRunHint.step(.userClosed, userDismissed: dismissed)
        guard step == .finish else { return }
        dismissed = true
        recording = false
        changes = nil
        stopWatchingSpaces()
        stopWatchingAnchor()
        model?.markFirstRunHintShown()
        closePopover(animated: true)
        popover.contentViewController = nil
        hideWindow()
    }

    private func activeSpaceChanged() {
        let step = FirstRunHint.step(
            .spaceChanged(popoverShowing: popover.isShown, statusItemVisible: !iconIsHidden()),
            userDismissed: dismissed
        )
        switch FirstRunHint.placement(step, windowShowing: panel.isVisible) {
        case .popover:
            if step == .reshow {
                closePopover(animated: false)
            }
            hideWindow()
            showPopover(animated: false)
        case .window:
            if popover.isShown {
                closePopover(animated: false)
            }
            showWindow()
        case .keepWindow:
            if popover.isShown {
                closePopover(animated: false)
            }
        case nil:
            break
        }
        if recording, isShowing {
            makeSurfaceKey()
        }
    }

    /// An accessory app is sometimes left inactive by the cooperative activate(),
    /// so the recorder would not see keys. Settings uses the same call.
    private func activateForTyping() {
        NSApp.activate(ignoringOtherApps: true)
        makeSurfaceKey()
        DispatchQueue.main.async { [weak self] in
            self?.makeSurfaceKey()
        }
    }

    private func makeSurfaceKey() {
        page.view.window?.makeKey()
    }

    private func anchorChanged() {
        guard !dismissed else { return }
        bindWindowNotifications()
        if iconIsHidden() {
            if popover.isShown {
                closePopover(animated: false)
            }
            if !panel.isVisible {
                showWindow()
            }
        } else if !popover.isShown {
            hideWindow()
            showPopover(animated: false)
        }
    }

    private func showPopover(animated: Bool) {
        guard let button = statusItem.button, button.window != nil else {
            showWindow()
            return
        }
        hideWindow()
        reload()
        popover.contentViewController = page
        popover.contentSize = fittedSize()
        let wasAnimating = popover.animates
        popover.animates = animated
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.animates = wasAnimating
    }

    private func showWindow() {
        guard !panel.isVisible else { return }
        if popover.isShown {
            closePopover(animated: false)
        }
        popover.contentViewController = nil
        reload()
        panel.contentViewController = page
        panel.setContentSize(fittedSize())
        panel.center()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func hideWindow() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        panel.contentViewController = nil
    }

    private func closePopover(animated: Bool) {
        guard popover.isShown else { return }
        let wasAnimating = popover.animates
        popover.animates = animated
        popover.performClose(nil)
        popover.animates = wasAnimating
    }

    private func updateSize() {
        let size = fittedSize()
        if popover.isShown {
            popover.contentSize = size
        }
        if panel.isVisible {
            panel.setContentSize(size)
        }
    }

    private func fittedSize() -> NSSize {
        page.view.layoutSubtreeIfNeeded()
        let size = page.view.fittingSize
        return NSSize(width: max(size.width, 340), height: max(size.height, 1))
    }

    private func iconIsHidden() -> Bool {
        StatusItemAnchor.isHidden(
            statusItemVisible: statusItem.isVisible,
            buttonFrame: buttonFrame(),
            displays: displays()
        )
    }

    private func buttonFrame() -> ScreenRect? {
        guard let frame = statusItem.button?.window?.frame else { return nil }
        return ScreenRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height)
    }

    private func displays() -> [MenuBarDisplay] {
        NSScreen.screens.map { screen in
            func box(_ rect: NSRect) -> ScreenRect {
                ScreenRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
            }
            func area(_ rect: NSRect?) -> ScreenRect? {
                guard let rect, rect.width > 0.5, rect.height > 0.5 else { return nil }
                return box(rect)
            }
            return MenuBarDisplay(
                frame: box(screen.frame),
                visibleFrame: box(screen.visibleFrame),
                topSafeInset: Double(screen.safeAreaInsets.top),
                auxiliaryTopLeft: area(screen.auxiliaryTopLeftArea),
                auxiliaryTopRight: area(screen.auxiliaryTopRightArea)
            )
        }
    }

    /// One notification when the desktop changes. Removed once the person closes the tip.
    private func watchSpaces() {
        guard spaceObserver == nil else { return }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.activeSpaceChanged()
        }
    }

    private func stopWatchingSpaces() {
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
        }
        spaceObserver = nil
    }

    private func startWatchingAnchor() {
        visibilityObservation = statusItem.observe(\.isVisible, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.anchorChanged() }
        }
        bindWindowNotifications()
    }

    private func bindWindowNotifications() {
        let window = statusItem.button?.window
        guard window !== observedWindow else { return }
        if let moveObserver {
            NotificationCenter.default.removeObserver(moveObserver)
        }
        if let resizeObserver {
            NotificationCenter.default.removeObserver(resizeObserver)
        }
        observedWindow = window
        moveObserver = nil
        resizeObserver = nil
        guard let window else { return }
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            self?.anchorChanged()
        }
        resizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            self?.anchorChanged()
        }
    }

    private func stopWatchingAnchor() {
        visibilityObservation = nil
        if let moveObserver {
            NotificationCenter.default.removeObserver(moveObserver)
        }
        if let resizeObserver {
            NotificationCenter.default.removeObserver(resizeObserver)
        }
        moveObserver = nil
        resizeObserver = nil
        observedWindow = nil
    }
}

/// The note itself. The controller decides what it says.
private final class FirstRunHintPage: NSViewController {
    var onSecondary: () -> Void = {}
    var onPrimary: () -> Void = {}

    private let titleLabel = NSTextField(wrappingLabelWithString: "")
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let footnoteLabel = NSTextField(wrappingLabelWithString: "")
    private let noteLabel = NSTextField(wrappingLabelWithString: "")
    private let secondaryButton = NSButton()
    private let primaryButton = NSButton()

    override func loadView() {
        let root = NSView()
        view = root
        root.setAccessibilityIdentifier(InterfaceIdentifiers.firstRunHint)
        configure(titleLabel, size: 13, weight: .semibold, color: .labelColor)
        configure(messageLabel, size: 13, weight: .regular, color: .labelColor)
        configure(footnoteLabel, size: 11, weight: .regular, color: .secondaryLabelColor)
        configure(noteLabel, size: 13, weight: .regular, color: .secondaryLabelColor)

        secondaryButton.bezelStyle = .rounded
        secondaryButton.target = self
        secondaryButton.action = #selector(secondaryClicked)
        secondaryButton.setAccessibilityIdentifier(InterfaceIdentifiers.firstRunHintSecondary)
        primaryButton.bezelStyle = .rounded
        primaryButton.target = self
        primaryButton.action = #selector(primaryClicked)
        primaryButton.setAccessibilityIdentifier(InterfaceIdentifiers.firstRunHintPrimary)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [spacer, secondaryButton, primaryButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        buttons.alignment = .centerY

        let stack = NSStackView(views: [titleLabel, messageLabel, footnoteLabel, noteLabel, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
            root.widthAnchor.constraint(equalToConstant: 340),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    func render(
        _ content: FirstRunHint.Content,
        note: String?,
        warning: Bool,
        secondaryEnabled: Bool,
        primaryEnabled: Bool
    ) {
        titleLabel.stringValue = content.title
        messageLabel.stringValue = content.message
        footnoteLabel.stringValue = content.footnote ?? ""
        footnoteLabel.isHidden = content.footnote == nil
        noteLabel.stringValue = note ?? ""
        noteLabel.isHidden = note == nil
        noteLabel.textColor = warning ? .systemRed : .secondaryLabelColor
        secondaryButton.title = content.secondaryButton
        secondaryButton.isEnabled = secondaryEnabled
        primaryButton.title = content.primaryButton
        primaryButton.isEnabled = primaryEnabled
        primaryButton.keyEquivalent = content.primaryIsDefault ? "\r" : ""
        view.layoutSubtreeIfNeeded()
    }

    private func configure(_ label: NSTextField, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.preferredMaxLayoutWidth = 308
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.setContentCompressionResistancePriority(.required, for: .vertical)
    }

    @objc private func secondaryClicked() {
        onSecondary()
    }

    @objc private func primaryClicked() {
        onPrimary()
    }
}
