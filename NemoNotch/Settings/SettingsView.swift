import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppSettings.self) var appSettings
    @Environment(AICLIMonitorService.self) var aiService
    @Environment(LauncherService.self) var launcherService
    @Environment(NotificationService.self) var notificationService
    @Environment(WeatherService.self) var weatherService
    @Environment(HermesService.self) var hermesService
    @Environment(OpenClawService.self) var openClawService

    @State private var selectedTab = 0
    @State private var showAppPicker = false
    @State private var cityDebounceTask: Task<Void, Never>? = nil

    var body: some View {
        TabView(selection: $selectedTab) {
            tabManagementView
                .tabItem { Label("settings.tabs", systemImage: "sidebar.left") }
                .tag(0)

            appListView
                .tabItem { Label("settings.app_list", systemImage: "square.grid.2x2") }
                .tag(1)

            claudeView
                .tabItem { Label("settings.tab.ai_agents", systemImage: "sparkles") }
                .tag(2)

            notificationListView
                .tabItem { Label("settings.notifications", systemImage: "bell.badge") }
                .tag(3)

            HotkeysSettingsView()
                .tabItem { Label("settings.hotkeys", systemImage: "keyboard") }
                .tag(4)

            PomodoroSettingsView()
                .tabItem { Label("settings.pomodoro.title", systemImage: "timer") }
                .tag(5)
        }
        .frame(width: 430, height: 460)
        .environment(\.locale, appSettings.currentLocale)
    }

    // MARK: - Tab Management

    private var tabManagementView: some View {
        Form {
            Section("settings.visible_tabs") {
                ForEach(Tab.allCases) { tab in
                    Toggle(tab.title, isOn: Binding(
                        get: { appSettings.enabledTabs.contains(tab) },
                        set: { enabled in
                            if enabled {
                                appSettings.enabledTabs.insert(tab)
                            } else if appSettings.enabledTabs.count > 1 {
                                appSettings.enabledTabs.remove(tab)
                            }
                        }
                    ))
                }
            }

            Section("settings.default_tab") {
                Picker("settings.default_tab_picker", selection: Binding(
                    get: { appSettings.defaultTab },
                    set: { appSettings.defaultTab = $0 }
                )) {
                    ForEach(Tab.sorted(appSettings.enabledTabs)) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
            }

            Section {
                TextField("settings.weather_city_placeholder", text: Binding(
                    get: { appSettings.weatherCity },
                    set: { appSettings.weatherCity = $0 }
                ))
                .onChange(of: appSettings.weatherCity) { _, newCity in
                    cityDebounceTask?.cancel()
                    cityDebounceTask = Task {
                        try? await Task.sleep(for: .milliseconds(800))
                        guard !Task.isCancelled else { return }
                        weatherService.updateCity(newCity)
                    }
                }
            } header: {
                Text("settings.weather_city")
            } footer: {
                Text("settings.weather_city_footer")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("settings.language") {
                Picker("settings.language", selection: Binding(
                    get: { appSettings.language },
                    set: { appSettings.language = $0 }
                )) {
                    ForEach(AppLanguage.allCases, id: \.self) { lang in
                        Text(languageDisplayName(lang)).tag(lang)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - App List

    private var appListView: some View {
        List {
            ForEach(Array(launcherService.apps.enumerated()), id: \.element.id) { index, app in
                HStack(spacing: 10) {
                    if let image = launcherService.icon(for: app) {
                        Image(nsImage: image)
                            .resizable()
                            .frame(width: 28, height: 28)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name)
                            .font(.body)
                        Text(app.bundleIdentifier)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        launcherService.removeApp(at: index)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 2)
            }
            .onMove { source, destination in
                launcherService.moveApp(from: source, to: destination)
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Text("settings.apps_count \(launcherService.apps.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    launcherService.scanInstalledApps()
                    showAppPicker = true
                } label: {
                    Label("settings.add_app", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)
        }
        .sheet(isPresented: $showAppPicker) {
            appPickerSheet
        }
    }

    private var appPickerSheet: some View {
        VStack(spacing: 0) {
            Text("settings.app_picker_title")
                .font(.headline)
                .padding(.top, 16)
                .padding(.bottom, 8)

            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("launcher.search_apps", text: Binding(
                    get: { launcherService.scanSearchText },
                    set: { launcherService.scanSearchText = $0 }
                ))
                .textFieldStyle(.plain)
                if !launcherService.scanSearchText.isEmpty {
                    Button {
                        launcherService.scanSearchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(.bar)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            List(launcherService.filteredScannedApps) { app in
                let isSelected = launcherService.apps.contains { $0.bundleIdentifier == app.bundleIdentifier }
                HStack(spacing: 10) {
                    if let icon = launcherService.icon(forBundleID: app.bundleIdentifier) {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 28, height: 28)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name)
                            .font(.body)
                        Text(app.bundleIdentifier)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(isSelected ? .blue : .secondary.opacity(0.5))
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    launcherService.toggleInstalledApp(app)
                }
                .padding(.vertical, 2)
            }
            .listStyle(.plain)

            HStack {
                Text("settings.apps_selected_count \(launcherService.apps.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("common.done") {
                    showAppPicker = false
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 400, height: 500)
    }

    // MARK: - AI CLI Hooks

    private var claudeView: some View {
        VStack(spacing: 16) {
            // Claude Code
            hookSection(
                name: "Claude Code",
                icon: "sparkles",
                isInstalled: aiService.claudeProvider.isHookInstalled,
                onInstall: {
                    appSettings.claudeEnabled = true
                    aiService.claudeProvider.installHooks()
                },
                onUninstall: {
                    appSettings.claudeEnabled = false
                    aiService.claudeProvider.uninstallHooks()
                }
            )

            Divider()

            // Gemini CLI
            hookSection(
                name: "Gemini CLI",
                icon: "sparkles",
                isInstalled: aiService.geminiProvider.isHookInstalled,
                onInstall: {
                    appSettings.geminiEnabled = true
                    aiService.geminiProvider.installHooks()
                },
                onUninstall: {
                    appSettings.geminiEnabled = false
                    aiService.geminiProvider.uninstallHooks()
                }
            )

            Divider()

            // Codex
            hookSection(
                name: "Codex",
                icon: "sparkles",
                isInstalled: aiService.codexProvider.isHookInstalled,
                onInstall: {
                    appSettings.codexEnabled = true
                    aiService.codexProvider.installHooks()
                },
                onUninstall: {
                    aiService.codexProvider.uninstallHooks()
                    appSettings.codexEnabled = false
                }
            )

            if aiService.codexProvider.isHookInstalled,
               aiService.store.sessions(for: .codex).isEmpty,
               appSettings.codexEnabled {
                Text("ai.codex.pending_trust")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.leading, 26)
            }

            Divider()

            // Hermes Agent
            hookSection(
                name: "Hermes Agent",
                icon: "brain",
                isInstalled: hermesService.isHookInstalled,
                onInstall: {
                    appSettings.hermesEnabled = true
                    hermesService.installHooks()
                },
                onUninstall: {
                    appSettings.hermesEnabled = false
                    hermesService.uninstallHooks()
                }
            )

            Divider()

            // OpenClaw — different semantics from hooks (connect/disconnect/revoke),
            // so it gets its own view shape instead of reusing hookSection.
            openClawSection

            Text("settings.hooks_description")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)

            if aiService.serverRunning {
                Label("settings.server_running", systemImage: "antenna.radiowaves.left.and.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding()
    }

    private func hookSection(
        name: String,
        icon: String,
        isInstalled: Bool,
        onInstall: @escaping () -> Void,
        onUninstall: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 8) {
            if isInstalled {
                Label("settings.hooks_installed \(name)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.title3)
            } else {
                Label("settings.hooks_not_installed \(name)", systemImage: "xmark.circle.fill")
                    .foregroundStyle(.red)
                    .font(.title3)
            }

            HStack(spacing: 12) {
                Button(isInstalled ? "settings.reinstall" : "settings.install_hooks") {
                    onInstall()
                }
                .controlSize(.large)

                if isInstalled {
                    Button("settings.uninstall_hooks", role: .destructive) {
                        onUninstall()
                    }
                    .controlSize(.large)
                }
            }
        }
    }

    private var openClawSection: some View {
        VStack(spacing: 8) {
            Label("settings.openclaw.title", systemImage: "brain")
                .font(.title3)
                .foregroundStyle(.primary)

            if openClawService.gatewayOnline {
                Label(
                    "settings.openclaw.connected \(openClawService.deviceIdShort)",
                    systemImage: "checkmark.circle.fill"
                )
                .foregroundStyle(.green)
                .font(.title3)
            } else {
                Label("settings.openclaw.disconnected", systemImage: "xmark.circle.fill")
                    .foregroundStyle(.red)
                    .font(.title3)
            }

            HStack(spacing: 12) {
                if appSettings.openClawEnabled {
                    Button("settings.openclaw.disconnect") {
                        appSettings.openClawEnabled = false
                        openClawService.disconnect()
                    }
                    .controlSize(.large)
                } else {
                    Button("settings.openclaw.connect") {
                        appSettings.openClawEnabled = true
                        openClawService.connect()
                    }
                    .controlSize(.large)
                }

                if openClawService.gatewayOnline {
                    Button("settings.openclaw.remove_device", role: .destructive) {
                        openClawService.removeDeviceSelf()
                    }
                    .controlSize(.large)
                    .disabled(openClawService.isRemovingDevice)
                }
            }
        }
    }

    // MARK: - Notification List

    private var notificationListView: some View {
        Form {
            if !notificationService.isAXTrusted {
                Section {
                    PermissionCard(
                        icon: "exclamationmark.triangle.fill",
                        titleKey: "permission.accessibility.title",
                        detailKey: "permission.accessibility.detail",
                        status: .notDetermined,
                        primary: .settingsOnly,
                        openSettings: { notificationService.openAccessibilitySettings() }
                    )
                    .padding(.vertical, 4)
                }
            }

            Section("settings.monitored_apps") {
                if appSettings.monitoredApps.isEmpty {
                    Text("settings.no_monitored_apps")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(appSettings.monitoredApps, id: \.self) { bundleID in
                        HStack {
                            if let icon = launcherService.icon(forBundleID: bundleID) {
                                Image(nsImage: icon)
                                    .resizable()
                                    .frame(width: 24, height: 24)
                            }
                            VStack(alignment: .leading) {
                                Text(appName(for: bundleID))
                                Text(bundleID)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                appSettings.monitoredApps.removeAll { $0 == bundleID }
                                notificationService.updateMonitoredApps(appSettings.monitoredApps)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red.opacity(0.6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets.sorted().reversed() {
                            appSettings.monitoredApps.remove(at: index)
                        }
                        notificationService.updateMonitoredApps(appSettings.monitoredApps)
                    }
                }
            }

            Section {
                Button("settings.add_monitored_app") {
                    let panel = NSOpenPanel()
                    panel.title = String(localized: "settings.select_monitored_app")
                    panel.canChooseFiles = true
                    panel.canChooseDirectories = false
                    panel.allowsMultipleSelection = false
                    panel.allowedContentTypes = [.application]
                    panel.directoryURL = URL(fileURLWithPath: "/Applications")

                    if panel.runModal() == .OK, let url = panel.url {
                        if let bundle = Bundle(url: url),
                           let bundleID = bundle.bundleIdentifier {
                            if !appSettings.monitoredApps.contains(bundleID) {
                                appSettings.monitoredApps.append(bundleID)
                                notificationService.updateMonitoredApps(appSettings.monitoredApps)
                            }
                        }
                    }
                }
            } header: {
                Text("settings.add_monitored_app")
            } footer: {
                Text("settings.monitored_footer")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private func appName(for bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           let bundle = Bundle(url: url),
           let name = bundle.localizedInfoDictionary?["CFBundleName"] as? String
           ?? bundle.infoDictionary?["CFBundleName"] as? String {
            return name
        }
        return bundleID
    }

    private func languageDisplayName(_ language: AppLanguage) -> String {
        switch language {
        case .system: return String(localized: "settings.language.system")
        case .en: return String(localized: "settings.language.en")
        case .zhHans: return String(localized: "settings.language.zh")
        }
    }
}
