import AppKit
import GridBackCore
import os

/// The first-run shortcut tip, as a popover under the menu bar icon.
///
/// If the icon is not visible, or it has no button window, the tip waits.
/// The flag stays unset until the person closes the tip, so a later launch
/// can show it again. There is no timer and no polling.
final class FirstRunHintController: NSObject {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let page = FirstRunHintPage()
    private var model: GridBackModel?
    private var recording = false
    private var note: String?
    private var noteIsWarning = false
    private var dismissed = false
    private var spaceObserver: NSObjectProtocol?
    private let log = Logger(subsystem: "com.jimmythefallony.GridBack", category: "hint")

    init(statusItem: NSStatusItem) {
        self.statusItem = statusItem
        super.init()
        popover.behavior = .applicationDefined
        popover.animates = true
        page.onChange = { [weak self] in self?.revealRecorder() }
        page.onDone = { [weak self] in self?.finish() }
        _ = page.view
    }

    deinit {
        stopWatchingSpaces()
    }

    /// Shows the tip when the menu bar icon can anchor it. A hidden icon does
    /// not write the flag. A later desktop change can still show the tip.
    func show(model: GridBackModel) {
        guard !dismissed else { return }
        self.model = model
        watchSpaces()
        guard canAnchor, !popover.isShown else {
            if !canAnchor {
                log.info("First-run hint waiting because the menu bar icon is not visible")
            }
            return
        }
        present(animated: true)
        log.info("First-run hint shown")
    }

    /// Close the tip if it is on screen. The shortcut handler opens the grid after this.
    func dismissIfShowing() {
        guard popover.isShown else { return }
        finish()
    }

    func consume(_ event: NSEvent) -> Bool {
        guard popover.isShown else { return false }
        let plain = event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
        if recording {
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

    private var isKeySurface: Bool {
        page.view.window?.isKeyWindow == true
    }

    private func reload() {
        guard let model else { return }
        let content = FirstRunHint.content(shortcutDisplay: model.shortcut.displayString)
        let prompt = note ?? (recording ? "Press a shortcut. Escape cancels." : nil)
        page.render(content, note: prompt, warning: noteIsWarning, changeEnabled: !recording)
        if popover.isShown {
            popover.contentSize = fittedSize()
        }
    }

    private func revealRecorder() {
        recording = true
        note = nil
        noteIsWarning = false
        reload()
        // An accessory app is sometimes left inactive by the cooperative activate(),
        // so the recorder would not see keys. Settings uses the same call.
        NSApp.activate(ignoringOtherApps: true)
        page.view.window?.makeKey()
        DispatchQueue.main.async { [weak self] in
            self?.page.view.window?.makeKey()
        }
    }

    private func adopt(_ chord: ShortcutChord) {
        guard let model else { return }
        model.tryAdoptShortcut(chord)
        let registered = model.hotkeyRegistrationStatus.map { !ShortcutNotices.registrationFailed($0) } ?? false
        if model.shortcut == chord, registered {
            recording = false
            note = nil
            noteIsWarning = false
        } else {
            note = model.shortcutStatus
            noteIsWarning = true
        }
        reload()
    }

    private func cancelRecording() {
        recording = false
        note = nil
        noteIsWarning = false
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

    /// Done, Escape, or the shortcut. This is the only path that writes the flag.
    private func finish() {
        let step = FirstRunHint.step(.userClosed, userDismissed: dismissed)
        guard step == .finish else { return }
        dismissed = true
        recording = false
        stopWatchingSpaces()
        model?.markFirstRunHintShown()
        closePopover(animated: true)
        popover.contentViewController = nil
    }

    private func activeSpaceChanged() {
        let step = FirstRunHint.step(
            .spaceChanged(popoverShowing: popover.isShown, statusItemVisible: canAnchor),
            userDismissed: dismissed
        )
        switch step {
        case .ignore, .finish:
            break
        case .show:
            present(animated: false)
        case .reshow:
            closePopover(animated: false)
            present(animated: false)
        case .skip:
            if popover.isShown {
                closePopover(animated: false)
            }
        }
        if recording, popover.isShown {
            page.view.window?.makeKey()
        }
    }

    private var canAnchor: Bool {
        statusItem.isVisible && statusItem.button?.window != nil
    }

    private func present(animated: Bool) {
        guard let button = statusItem.button, button.window != nil else { return }
        reload()
        popover.contentViewController = page
        popover.contentSize = fittedSize()
        let wasAnimating = popover.animates
        popover.animates = animated
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.animates = wasAnimating
    }

    private func closePopover(animated: Bool) {
        guard popover.isShown else { return }
        let wasAnimating = popover.animates
        popover.animates = animated
        popover.performClose(nil)
        popover.animates = wasAnimating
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

    private func fittedSize() -> NSSize {
        page.view.layoutSubtreeIfNeeded()
        let size = page.view.fittingSize
        return NSSize(width: max(size.width, 340), height: max(size.height, 1))
    }
}

/// The note itself. The controller decides what it says.
private final class FirstRunHintPage: NSViewController {
    var onChange: () -> Void = {}
    var onDone: () -> Void = {}

    private let titleLabel = NSTextField(wrappingLabelWithString: "")
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let footnoteLabel = NSTextField(wrappingLabelWithString: "")
    private let noteLabel = NSTextField(wrappingLabelWithString: "")
    private let changeButton = NSButton()
    private let doneButton = NSButton()

    override func loadView() {
        let root = NSView()
        view = root
        root.setAccessibilityIdentifier(InterfaceIdentifiers.firstRunHint)
        configure(titleLabel, size: 13, weight: .semibold, color: .labelColor)
        configure(messageLabel, size: 13, weight: .regular, color: .labelColor)
        configure(footnoteLabel, size: 11, weight: .regular, color: .secondaryLabelColor)
        configure(noteLabel, size: 13, weight: .regular, color: .secondaryLabelColor)

        changeButton.bezelStyle = .rounded
        changeButton.target = self
        changeButton.action = #selector(changeClicked)
        changeButton.setAccessibilityIdentifier(InterfaceIdentifiers.firstRunHintSecondary)
        doneButton.bezelStyle = .rounded
        doneButton.keyEquivalent = "\r"
        doneButton.target = self
        doneButton.action = #selector(doneClicked)
        doneButton.setAccessibilityIdentifier(InterfaceIdentifiers.firstRunHintPrimary)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [spacer, changeButton, doneButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8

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

    func render(_ content: FirstRunHint.Content, note: String?, warning: Bool, changeEnabled: Bool) {
        titleLabel.stringValue = content.title
        messageLabel.stringValue = content.message
        footnoteLabel.stringValue = content.footnote
        noteLabel.stringValue = note ?? ""
        noteLabel.isHidden = note == nil
        noteLabel.textColor = warning ? .systemRed : .secondaryLabelColor
        changeButton.title = content.changeButton
        changeButton.isEnabled = changeEnabled
        doneButton.title = content.doneButton
        view.layoutSubtreeIfNeeded()
    }

    private func configure(_ label: NSTextField, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.preferredMaxLayoutWidth = 308
        label.maximumNumberOfLines = 0
        label.setContentCompressionResistancePriority(.required, for: .vertical)
    }

    @objc private func changeClicked() { onChange() }
    @objc private func doneClicked() { onDone() }
}
