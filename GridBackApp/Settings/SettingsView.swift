import GridBackCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: GridBackModel
    @ObservedObject var loginItem: LoginItemModel
    @ObservedObject var chrome: SettingsChrome

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        shortcutSection
                        Divider()
                        loginSection
                        Divider()
                        hapticSection
                        Divider()
                        launchpadSection
                        Divider()
                        layoutFileSection
                        if model.folderAccessReady {
                            folderSection(
                                place: model.folderAccessPlace.map {
                                    FolderAccessStatusCopy.placePhrase($0, volumeKind: model.folderAccessVolumeKind)
                                },
                                status: FolderAccessStatusCopy.line(model.folderAccessStatus),
                                detail: FolderAccessStatusCopy.detail(model.folderAccessStatus),
                                hint: FolderAccessStatusCopy.hint(for: model.folderAccessStatus),
                                action: FolderAccessStatusCopy.action(model.folderAccessStatus),
                                busy: model.folderAccessBusy
                            )
                        } else if let folder = previewFolder {
                            folderSection(
                                place: folder.place,
                                status: folder.status,
                                detail: folder.detail,
                                hint: folder.hint,
                                action: .openPrivacySettings,
                                busy: false
                            )
                        }

                        if let note = model.quitNote {
                            QuitNote(
                                text: note,
                                foreground: Color.secondary,
                                background: Color.primary.opacity(0.08)
                            )
                            .id(model.quitNoteID)
                        } else if let note = previewQuitNote {
                            Text(note)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Divider()
                        HowToUseSection(model: model)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .accessibilityIdentifier(SettingsFrame.scrollID)
                .onAppear {
                    revealRequestedSection(proxy)
                }
                .onChange(of: chrome.scrollToken) { _, _ in
                    revealRequestedSection(proxy)
                }
            }

            if let versionLine {
                Text(versionLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(versionLine)
                    .accessibilityIdentifier(SettingsFrame.versionID)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
            }
        }
        .frame(
            width: CGFloat(SettingsFrame.contentWidth),
            height: chrome.contentHeight,
            alignment: .topLeading
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(InterfaceIdentifiers.settings)
        .onAppear {
            loginItem.refresh()
            model.refreshLaunchpadImportAvailability()
            model.refreshHotCornerConflict()
        }
    }

    /// The requested section is scrolled into place without animation.
    /// A second pass waits until the scroll view has a height.
    private func revealRequestedSection(_ proxy: ScrollViewProxy) {
        guard let sectionID = chrome.sectionID else { return }
        scroll(proxy, to: sectionID)
        DispatchQueue.main.async {
            scroll(proxy, to: sectionID)
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to sectionID: String) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            proxy.scrollTo(sectionID, anchor: .top)
        }
    }

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "Keyboard shortcut"))
                .font(.headline)
            Text(model.shortcut.displayString)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .accessibilityLabel(String(localized: "Current shortcut \(model.shortcut.displayString)"))
                .accessibilityIdentifier(InterfaceIdentifiers.shortcut)

            if let failure = model.hotkeyFailure ?? previewHotkeyFailure {
                Text(failure)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let note = model.voiceOverShortcutNote ?? previewVoiceOverNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(model.shortcutStatus ?? String(localized: "The starting shortcut is Control-Option-G. Include Control, Option, or Command."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button(model.isRecordingShortcut ? String(localized: "Press a shortcut…") : String(localized: "Change Shortcut")) {
                    model.beginShortcutRecording()
                }
                .disabled(model.isRecordingShortcut)
                Button(String(localized: "Reset to Default")) {
                    model.resetShortcutToDefault()
                }
            }

            if let note = ShortcutNotices.bareF4Note(for: model.shortcut) {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(String(localized: "GridBack listens for this shortcut while it is running in the menu bar. If a shortcut can't be registered, open the grid from the menu and try a different one."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker(String(localized: "Hot corner"), selection: Binding(
                get: { model.hotCorner },
                set: { model.setHotCorner($0) }
            )) {
                ForEach(HotCorner.allCases, id: \.self) { corner in
                    Text(corner.displayLabel).tag(corner)
                }
            }
            .accessibilityIdentifier(InterfaceIdentifiers.hotCorner)

            if let note = model.hotCornerConflictNote {
                Text(note)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(InterfaceIdentifiers.hotCornerConflict)
            }

            Toggle(String(localized: "Trackpad pinch"), isOn: Binding(
                get: { model.trackpadPinchEnabled },
                set: { model.setTrackpadPinchEnabled($0) }
            ))
            .accessibilityIdentifier(InterfaceIdentifiers.trackpadPinch)

            Text(String(localized: "Pinch in with 4 or 5 fingers to open, pinch out to close"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.trackpadPinchEnabled {
                Text(String(localized: "If macOS opens another gesture, turn off the Launchpad pinch in System Settings → Trackpad."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(InterfaceIdentifiers.trackpadPinchNote)
            }
        }
    }

    private var loginSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(String(localized: "Start GridBack at login"), isOn: Binding(
                get: { loginItem.state.isOn },
                set: { loginItem.setEnabled($0) }
            ))
            .id(loginItem.revision)

            if let failure = loginItem.state.failure {
                Text(failureMessage(failure))
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else if showsPreviewNotices {
                Text(failureMessage(.couldNotTurnOn))
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if loginItem.state.needsApproval || showsPreviewNotices {
                Text(String(localized: "macOS needs your approval in Login Items before GridBack will open at login."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(String(localized: "Open Login Items")) {
                    loginItem.openSystemSettingsLoginItems()
                }
            }

            if loginItem.state.notFound || showsPreviewNotices {
                Text(String(localized: "macOS can't use this copy of GridBack for login. Move GridBack into your Applications folder and open that copy, then try again."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var hapticSection: some View {
        Toggle(String(localized: "Trackpad feedback when making folders"), isOn: Binding(
            get: { model.folderDropHaptic },
            set: { model.setFolderDropHaptic($0) }
        ))
    }

    private var layoutFileSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "Your layout"))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(InterfaceIdentifiers.layoutFileHeading)
            HStack(spacing: 10) {
                Button(String(localized: "Export layout…")) {
                    model.exportLayout()
                }
                .accessibilityLabel(String(localized: "Export layout"))
                .accessibilityIdentifier(InterfaceIdentifiers.exportLayout)
                Button(String(localized: "Restore layout…")) {
                    model.restoreLayout()
                }
                .accessibilityLabel(String(localized: "Restore layout"))
                .accessibilityIdentifier(InterfaceIdentifiers.restoreLayout)
            }
            Text(String(localized: "Save your layout to a file, or bring a saved layout back. GridBack names any app from that file that isn't on this Mac."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(InterfaceIdentifiers.layoutFileNote)
        }
    }

    private var launchpadSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button(String(localized: "Import old Launchpad layout…")) {
                model.importOldLaunchpadLayout()
            }
            .disabled(model.launchpadImportAvailability != .ready)

            if let reason = model.launchpadImportAvailability.reason ?? previewLaunchpadReason {
                Text(reason)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func folderSection(
        place: String?,
        status: String,
        detail: String?,
        hint: String?,
        action: FolderAccessAction?,
        busy: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider()
            Text(FolderAccessStatusCopy.rowTitle)
                .font(.headline)
            if let place {
                Text(place)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .center, spacing: 12) {
                Text(status)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let action {
                    Button(FolderAccessStatusCopy.buttonTitle(action)) {
                        switch action {
                        case .allow:
                            model.requestFolderAllow()
                        case .askAgain:
                            model.requestFolderAskAgain()
                        case .openPrivacySettings:
                            model.openFolderPrivacySettings()
                        }
                    }
                    .disabled(busy)
                }
            }
            if let detail {
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let hint {
                Text(hint)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// CFBundleShortVersionString and CFBundleVersion from this app's bundle.
    private var versionLine: String? {
        AppVersionCopy.line(
            shortVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        )
    }

    private func failureMessage(_ failure: LoginItemFailure) -> String {
        switch failure {
        case .couldNotTurnOn:
            return String(localized: "GridBack couldn't turn on start at login.")
        case .couldNotTurnOff:
            return String(localized: "GridBack couldn't turn off start at login.")
        }
    }

    private struct PreviewFolder {
        var place: String
        var status: String
        var detail: String
        var hint: String
    }

    /// True only for a debug launch that asks to show every optional notice.
    private var showsPreviewNotices: Bool {
        #if DEBUG
        SettingsNoticesPreview.isEnabled(arguments: ProcessInfo.processInfo.arguments)
        #else
        false
        #endif
    }

    private var previewHotkeyFailure: String? {
        #if DEBUG
        showsPreviewNotices ? SettingsNoticesPreview.sample.hotkeyFailure : nil
        #else
        nil
        #endif
    }

    private var previewVoiceOverNote: String? {
        #if DEBUG
        showsPreviewNotices ? SettingsNoticesPreview.sample.voiceOverNote : nil
        #else
        nil
        #endif
    }

    private var previewLaunchpadReason: String? {
        #if DEBUG
        showsPreviewNotices ? SettingsNoticesPreview.sample.launchpadReason : nil
        #else
        nil
        #endif
    }

    private var previewFolder: PreviewFolder? {
        #if DEBUG
        guard showsPreviewNotices else { return nil }
        let sample = SettingsNoticesPreview.sample
        return PreviewFolder(
            place: sample.folderPlace,
            status: sample.folderStatus,
            detail: sample.folderDetail,
            hint: sample.folderHint
        )
        #else
        return nil
        #endif
    }

    private var previewQuitNote: String? {
        #if DEBUG
        showsPreviewNotices ? SettingsNoticesPreview.sample.quitNote : nil
        #else
        nil
        #endif
    }
}

/// Window height, and a section id to scroll into view.
final class SettingsChrome: ObservableObject {
    @Published var contentHeight: CGFloat = CGFloat(SettingsFrame.preferredContentHeight)
    /// Accessibility id inside the scroll view. Nil leaves the scroll position alone.
    @Published var sectionID: String?
    /// Bumps when a section should be revealed, including when the window is already open.
    @Published private(set) var scrollToken = 0

    func reveal(_ sectionID: String?) {
        self.sectionID = sectionID
        guard sectionID != nil else { return }
        scrollToken += 1
    }
}

/// One heading and one element per line. The shortcut line reads `model.shortcut`.
private struct HowToUseSection: View {
    @ObservedObject var model: GridBackModel

    var body: some View {
        let lines = HowToUseGridBack.lines(shortcut: model.shortcut)
        VStack(alignment: .leading, spacing: 14) {
            Text(HowToUseGridBack.heading)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(HowToUseGridBack.sectionID)
                .id(HowToUseGridBack.sectionID)
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                Text(line.text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(line.accessibilityLabel)
                    .accessibilityIdentifier(index == 0 ? HowToUseGridBack.shortcutLineID : "howToLine.\(index)")
            }
        }
        .accessibilityElement(children: .contain)
    }
}
