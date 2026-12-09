import AppKit
import Combine
import GridBackCore
import os

/// The first-run shortcut tip.
///
/// A popover hangs from the menu bar icon. When that icon is hidden, the same
/// note is a small window in the centre of the screen. Visibility comes from
/// `NSStatusItem.isVisible` and from the button window moving or resizing.
/// There is no timer and no polling.
final class FirstRunHintController: NSObject, NSPopoverDelegate, NSWindowDelegate {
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
    private var localNote: String?
    private var localNoteIsWarning = false
    private var dismissed = false
    private var replacing = false
    private var placement: Placement?
    private var visibilityObservation: NSKeyValueObservation?
    private var observedWindow: NSWindow?
    private var moveObserver: NSObjectProtocol?
    private var resizeObserver: NSObjectProtocol?
    private let log = Logger(subsystem: "com.jimmythefallony.GridBack", category: "hint")

    private enum Placement {
        case popover
        case window
    }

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
        panel.collectionBehavior = [.moveToActiveSpace]
        panel.delegate = self
        popover.behavior = .applicationDefined
        popover.animates = true
        popover.delegate = self
        page.onSecondary = { [weak self] in self?.performSecondary() }
        page.onPrimary = { [weak self] in self?.performPrimary() }
        _ = page.view
    }

    func show(model: GridBackModel) {
        guard !dismissed, !isShowing else { return }
        self.model = model
        model.markFirstRunHintShown()
        changes = model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.reload() }
        }
        reload()
        startWatchingAnchor()
        applyPlacement()
        let hidden = placement == .window
        log.info("First-run hint shown window=\(hidden, privacy: .public)")
    }

    /// Close the tip if it is on screen. The shortcut handler opens the grid after this.
    func dismissIfShowing() {
        guard isShowing else { return }
        dismiss()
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
        let plainEscape = plain && event.keyCode == SearchKeyRouting.escapeKeyCode
        guard plainEscape, isKeySurface else { return false }
        dismiss()
        return true
    }

    func popoverDidClose(_ notification: Notification) {
        guard !replacing, !dismissed else { return }
        dismissed = true
        recording = false
        stopWatchingAnchor()
        changes = nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        dismiss()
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
        let note = displayNote()
        page.render(
            content,
            note: note.text,
            warning: note.warning,
            secondaryEnabled: buttonEnabled(content.secondaryAction),
            primaryEnabled: buttonEnabled(content.primaryAction)
        )
        updateSize()
    }

    private func displayNote() -> (text: String?, warning: Bool) {
        if let localNote { return (localNote, localNoteIsWarning) }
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
            dismiss()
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
        localNote = nil
        localNoteIsWarning = false
        reload()
        activateForTyping()
    }

    private func adopt(_ chord: ShortcutChord) {
        localNote = nil
        localNoteIsWarning = false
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
            localNote = nil
            localNoteIsWarning = false
        } else {
            localNote = model.shortcutStatus
            localNoteIsWarning = true
        }
        reload()
    }

    private func cancelRecording() {
        pending = nil
        localNote = nil
        localNoteIsWarning = false
        if FirstRunHint.recorder(for: currentVariant) == .onRequest {
            askedForRecorder = false
        }
        reload()
    }

    private func reject(_ rejection: ShortcutRejection) {
        switch rejection {
        case .needsModifier:
            localNote = "Include Control, Option, or Command."
        case .modifierKeyOnly:
            localNote = "Press a letter, number, or function key together with Control, Option, or Command."
        }
        localNoteIsWarning = true
        reload()
    }

    private func dismiss() {
        guard !dismissed else { return }
        dismissed = true
        recording = false
        replacing = true
        if popover.isShown {
            popover.performClose(nil)
        }
        popover.contentViewController = nil
        panel.orderOut(nil)
        panel.contentViewController = nil
        replacing = false
        stopWatchingAnchor()
        changes = nil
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

    private func applyPlacement() {
        guard !dismissed else { return }
        let next: Placement = iconIsHidden() ? .window : .popover
        guard next != placement else { return }
        placement = next
        switch next {
        case .popover:
            showPopover()
        case .window:
            showWindow()
        }
        if recording {
            activateForTyping()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else {
            placement = .window
            showWindow()
            return
        }
        replacing = true
        if panel.isVisible {
            panel.orderOut(nil)
        }
        panel.contentViewController = nil
        popover.contentViewController = page
        popover.contentSize = fittedSize()
        replacing = false
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func showWindow() {
        replacing = true
        if popover.isShown {
            popover.performClose(nil)
        }
        popover.contentViewController = nil
        panel.contentViewController = page
        panel.setContentSize(fittedSize())
        replacing = false
        panel.center()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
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

    private func startWatchingAnchor() {
        visibilityObservation = statusItem.observe(\.isVisible, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.anchorChanged() }
        }
        bindWindowNotifications()
    }

    private func anchorChanged() {
        guard !dismissed else { return }
        bindWindowNotifications()
        applyPlacement()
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

    deinit {
        stopWatchingAnchor()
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
    private let stack = NSStackView()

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

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        for item in [titleLabel, messageLabel, footnoteLabel, noteLabel] {
            stack.addArrangedSubview(item)
        }
        stack.addArrangedSubview(buttons)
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
