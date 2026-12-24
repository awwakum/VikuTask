import AppKit
import SwiftUI
import VikunjaCore

/// Preferences window managing Connection, General behavior, Language, and Global Hotkey.
struct SettingsView: View {
    @Bindable var store: AppStore

    var body: some View {
        TabView {
            ConnectionSettingsTab(store: store)
                .tabItem {
                    Label(L10n.string("settings.tab_connection"), systemImage: "network")
                }

            GeneralSettingsTab(store: store)
                .tabItem {
                    Label(L10n.string("settings.tab_general"), systemImage: "gearshape")
                }

            AppearanceSettingsTab(store: store)
                .tabItem {
                    Label(L10n.string("settings.tab_appearance"), systemImage: "textformat.size")
                }

            ShortcutSettingsTab(store: store)
                .tabItem {
                    Label(L10n.string("settings.tab_shortcut"), systemImage: "keyboard")
                }
        }
        .padding(20)
        .frame(width: 540, height: 440)
        .id(store.language)
    }
}

private struct ConnectionSettingsTab: View {
    @Bindable var store: AppStore
    @State private var serverURL: String
    @State private var tokenInput: String
    @State private var statusMessage: String?

    init(store: AppStore) {
        self.store = store
        self._serverURL = State(initialValue: store.serverURLString)
        self._tokenInput = State(initialValue: store.storedToken())
    }

    var body: some View {
        Form {
            TextField(L10n.string("onboarding.server_url"), text: $serverURL)
            SecureField(L10n.string("onboarding.api_token"), text: $tokenInput)

            if let user = store.currentUser {
                Text(L10n.formatted("settings.connected_as", user.displayName))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let version = store.serverInfo?.version {
                Text(L10n.formatted("settings.server_version", version))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(store.errorBannerMessage == nil ? Color.green : Color.red)
            }

            HStack {
                Button(L10n.string("settings.update_connection")) {
                    Task {
                        let ok = await store.testAndConnect(serverURL: serverURL, token: tokenInput)
                        statusMessage = ok
                            ? (store.currentUser.map { L10n.formatted("settings.connected_as", $0.displayName) } ?? "OK")
                            : store.errorBannerMessage
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isTestingConnection)

                Spacer()

                if store.isConfigured {
                    Button(L10n.string("settings.disconnect"), role: .destructive) {
                        Task { await store.disconnect() }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var store: AppStore
    @State private var notificationTestStatus: (success: Bool, message: String)?

    var body: some View {
        Form {
            Picker(L10n.string("settings.language"), selection: $store.language) {
                Text(L10n.string("language.system")).tag(AppLanguage.system)
                Text(L10n.string("language.russian")).tag(AppLanguage.russian)
                Text(L10n.string("language.english")).tag(AppLanguage.english)
            }

            Picker(L10n.string("settings.polling_interval"), selection: $store.pollingIntervalSeconds) {
                ForEach([30, 60, 120, 300], id: \.self) { sec in
                    Text(L10n.formatted("settings.polling_seconds", sec)).tag(sec)
                }
            }

            HStack {
                Text(L10n.string("settings.default_project"))
                Spacer()
                ProjectHierarchyPicker(
                    projects: store.flattenedProjects,
                    selection: $store.preferredDefaultProjectId,
                    includeNoneOption: true,
                    noneTitle: "Auto"
                )
                .frame(maxWidth: 220)
            }

            Toggle(L10n.string("settings.notifications"), isOn: $store.notificationsEnabled)

            HStack {
                Button(L10n.string("settings.test_notification")) {
                    Task {
                        notificationTestStatus = await store.sendTestNotification()
                    }
                }
                if let status = notificationTestStatus {
                    Text(status.message)
                        .font(.caption)
                        .foregroundStyle(status.success ? Color.green : Color.red)
                }
                Spacer()
            }

            Toggle(L10n.string("settings.menubar_count"), isOn: $store.showMenuBarCount)
            Toggle(L10n.string("settings.dock_when_closed"), isOn: $store.showDockIconWhenClosed)

            Toggle(
                L10n.string("settings.launch_at_login"),
                isOn: Binding(
                    get: { store.isLaunchAtLoginEnabled },
                    set: { store.setLaunchAtLogin($0) }
                )
            )

            HStack {
                Spacer()
                Button(L10n.string("settings.clear_cache")) {
                    Task { await store.clearCacheOnly() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AppearanceSettingsTab: View {
    @Bindable var store: AppStore

    var body: some View {
        Form {
            Section(L10n.string("settings.font_section")) {
                FontSizePickerRow(
                    title: L10n.string("settings.font_task_list"),
                    selection: $store.taskListFontSize
                )
                FontSizePickerRow(
                    title: L10n.string("settings.font_project_list"),
                    selection: $store.projectListFontSize
                )
                FontSizePickerRow(
                    title: L10n.string("settings.font_smart_list"),
                    selection: $store.smartListFontSize
                )
            }

            HStack {
                Spacer()
                Button(L10n.string("settings.font_reset")) {
                    store.resetFontSizes()
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct FontSizePickerRow: View {
    let title: String
    @Binding var selection: Double

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(AppStore.availableFontSizes, id: \.self) { size in
                let label = size == AppStore.defaultFontSize
                    ? "\(Int(size)) pt (\(L10n.string("settings.font_default_suffix")))"
                    : "\(Int(size)) pt"
                Text(label).tag(size)
            }
        }
    }
}

private struct ShortcutSettingsTab: View {
    @Bindable var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.string("settings.hotkey_title"))
                .font(.headline)

            Text(L10n.string("settings.hotkey_description"))
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                ShortcutRecorderButton(shortcut: $store.hotKeyShortcut)

                Button(L10n.string("settings.hotkey_reset")) {
                    store.hotKeyShortcut = .defaultShortcut
                }
            }

            Spacer()
        }
        .padding(8)
    }
}

private struct ShortcutRecorderButton: NSViewRepresentable {
    @Binding var shortcut: HotKeyShortcut

    func makeNSView(context: Context) -> RecorderNSButton {
        let button = RecorderNSButton(title: shortcut.displayString) { newShortcut in
            shortcut = newShortcut
        }
        return button
    }

    func updateNSView(_ nsView: RecorderNSButton, context: Context) {
        if !nsView.isRecording {
            nsView.title = shortcut.displayString
        }
    }
}

private final class RecorderNSButton: NSButton {
    var isRecording = false
    private let onCapture: (HotKeyShortcut) -> Void
    private var monitor: Any?

    init(title: String, onCapture: @escaping (HotKeyShortcut) -> Void) {
        self.onCapture = onCapture
        super.init(frame: .zero)
        self.title = title
        self.bezelStyle = .rounded
        self.target = self
        self.action = #selector(toggleRecording)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        title = L10n.string("settings.hotkey_recording")
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let mods = HotKeyShortcut.carbonModifiers(from: event.modifierFlags)
            if event.keyCode == 53 { // Escape cancels recording
                self.stopRecording()
                return nil
            }
            guard mods != 0 else {
                return nil
            }
            let captured = HotKeyShortcut(keyCode: UInt32(event.keyCode), carbonModifiers: mods)
            self.onCapture(captured)
            self.stopRecording(displayTitle: captured.displayString)
            return nil
        }
    }

    private func stopRecording(displayTitle: String? = nil) {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if let displayTitle {
            title = displayTitle
        }
    }
}
