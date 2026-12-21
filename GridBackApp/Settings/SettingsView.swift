import GridBackCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: GridBackModel
    @ObservedObject var loginItem: LoginItemModel
    @ObservedObject var chrome: SettingsChrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                switch chrome.tab {
                case .general:
                    scrolling { generalForm }
                case .opening:
                    scrolling { openingForm }
                case .layout:
                    scrolling { layoutForm }
                case .help:
                    scrolling { helpForm }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transaction { transaction in
                if reduceMotion {
                    transaction.disablesAnimations = true
                }
            }

            quitFooter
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

    private func scrolling<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let page = content()
        return ScrollViewReader { proxy in
            ScrollView {
                page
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

    private var generalForm: some View {
        Form {
            Section {
                loginSection
                    .id(SettingsSectionID.loginItem)
            }
            Section {
                hapticSection
                    .id(SettingsSectionID.folderHaptic)
            }
        }
        .formStyle(.grouped)
    }

    private var openingForm: some View {
        Form {
            Section {
                shortcutSection
                    .id(SettingsSectionID.shortcut)
            }
            Section {
                hotCornerSection
                    .id(SettingsSectionID.hotCorner)
            }
            Section {
                pinchSection
                    .id(SettingsSectionID.trackpadPinch)
            }
        }
        .formStyle(.grouped)
    }

    private var layoutForm: some View {
        Form {
            Section {
                layoutFileSection
                    .id(SettingsSectionID.layoutFileHeading)
            }
            Section {
                launchpadSection
                    .id(SettingsSectionID.launchpadImport)
            }
            if model.folderAccessReady {
                Section {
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
                    .id(SettingsSectionID.wallpaperFolder)
                }
            } else if let folder = previewFolder {
                Section {
                    folderSection(
                        place: folder.place,
                        status: folder.status,
                        detail: folder.detail,
                        hint: folder.hint,
                        action: .openPrivacySettings,
                        busy: false
                    )
                    .id(SettingsSectionID.wallpaperFolder)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var helpForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            Form {
                Section {
                    HowToUseSection(model: model)
                }
            }
            .formStyle(.grouped)
            if let versionLine {
                Text(versionLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(versionLine)
                    .accessibilityIdentifier(SettingsFrame.versionID)
                    .id(SettingsSectionID.version)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
            }
        }
    }

    @ViewBuilder
    private var quitFooter: some View {
        if let note = model.quitNote {
            HStack {
                Spacer(minLength: 0)
                QuitNote(
                    text: note,
                    foreground: Color.secondary,
                    background: Color.primary.opacity(0.08)
                )
                .id(model.quitNoteID)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .padding(.top, 4)
            .padding(.bottom, 12)
        } else if let note = previewQuitNote {
            Text(note)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .padding(.bottom, 12)
        }
    }

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Keyboard shortcut"))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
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

            Text(model.shortcutStatus ?? ShortcutNotices.settingsHint)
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
                MacOverlapNote(text: note, pane: .keyboard)
            }

            Text(String(localized: "GridBack listens for this shortcut while it is running in the menu bar. If a shortcut can't be registered, open the grid from the menu and try a different one."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hotCornerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(String(localized: "Hot corner"), selection: Binding(
                get: { model.hotCorner },
                set: { model.setHotCorner($0) }
            )) {
                ForEach(HotCorner.allCases, id: \.self) { corner in
                    Text(corner.displayLabel).tag(corner)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier(InterfaceIdentifiers.hotCorner)

            if let note = model.hotCornerConflictNote {
                MacOverlapNote(
                    text: note,
                    pane: .desktopAndDock,
                    identifier: InterfaceIdentifiers.hotCornerConflict
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pinchSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(String(localized: "Trackpad pinch"), isOn: Binding(
                get: { model.trackpadPinchEnabled },
                set: { model.setTrackpadPinchEnabled($0) }
            ))
            .accessibilityIdentifier(InterfaceIdentifiers.trackpadPinch)

            Text(TrackpadPinchSetting.detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.trackpadPinchEnabled {
                MacOverlapNote(
                    text: TrackpadPinchSetting.systemGestureNote,
                    pane: .trackpad,
                    identifier: InterfaceIdentifiers.trackpadPinchNote
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var loginSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(String(localized: "Start GridBack at login"), isOn: Binding(
                get: { loginItem.state.isOn },
                set: { loginItem.setEnabled($0) }
            ))
            .id(loginItem.revision)
            .accessibilityIdentifier(InterfaceIdentifiers.loginItem)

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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hapticSection: some View {
        Toggle(String(localized: "Trackpad feedback when making folders"), isOn: Binding(
            get: { model.folderDropHaptic },
            set: { model.setFolderDropHaptic($0) }
        ))
        .accessibilityIdentifier(InterfaceIdentifiers.folderHaptic)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var layoutFileSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Backup & restore"))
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var launchpadSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Old Launchpad layout"))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(InterfaceIdentifiers.launchpadImport)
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func folderSection(
        place: String?,
        status: String,
        detail: String?,
        hint: String?,
        action: FolderAccessAction?,
        busy: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(FolderAccessStatusCopy.rowTitle)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(InterfaceIdentifiers.wallpaperFolder)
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
        .frame(maxWidth: .infinity, alignment: .leading)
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

/// Hidden when the trigger does not overlap macOS. The link only opens System Settings.
private struct MacOverlapNote: View {
    var text: String
    var pane: SystemSettingsPane
    var identifier: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .gridAccessibilityIdentifier(identifier)
                    Button(SystemSettingsLink.openButtonTitle) {
                        SystemSettingsOpener.open(pane)
                    }
                    .buttonStyle(.link)
                    .accessibilityLabel(pane.accessibilityLabel)
                }
            }
        }
    }
}

/// Window height, the selected tab, and a section id to scroll into view.
final class SettingsChrome: ObservableObject {
    @Published var contentHeight: CGFloat = CGFloat(SettingsFrame.preferredContentHeight)
    /// The toolbar and the page both follow this.
    @Published private(set) var tab: SettingsTab = .general
    /// Accessibility id inside the selected tab. Nil leaves the scroll position alone.
    @Published var sectionID: String?
    /// Bumps when a section should be revealed, including when the window is already open.
    @Published private(set) var scrollToken = 0
    /// Keeps the toolbar selection on the same tab. The window controller sets this.
    var onTabChange: ((SettingsTab) -> Void)?

    /// A click on a toolbar tab. Does not scroll.
    func select(_ tab: SettingsTab) {
        guard tab != self.tab else { return }
        self.tab = tab
        sectionID = nil
        onTabChange?(tab)
    }

    /// Switches to the tab that holds `sectionID`, then scrolls that section into view.
    /// Nil leaves the current tab alone.
    func reveal(_ sectionID: String?) {
        let destination = SettingsReveal.destination(sectionID: sectionID, current: tab)
        if destination.tab != tab {
            tab = destination.tab
            onTabChange?(destination.tab)
        }
        self.sectionID = destination.sectionID
        guard destination.sectionID != nil else { return }
        scrollToken += 1
    }
}

/// One heading and one element per line. The shortcut line reads `model.shortcut`.
private struct HowToUseSection: View {
    @ObservedObject var model: GridBackModel

    var body: some View {
        let lines = HowToUseGridBack.lines(shortcut: model.shortcut)
        VStack(alignment: .leading, spacing: 12) {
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}
