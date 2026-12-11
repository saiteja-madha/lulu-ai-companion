import SwiftUI
import AppKit

struct SuggestedRegex: View {
    let advice: Advice
    var compact = false

    var body: some View {
        if advice.action != .review, let pattern = advice.regex, !pattern.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Manual regex").font(.caption.weight(.semibold))
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(pattern)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(compact ? 2 : nil)
                        .help(pattern)
                    if !compact {
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(pattern, forType: .string)
                        }
                        .controlSize(.small)
                        .accessibilityLabel("Copy regex")
                    }
                }
                if !compact {
                    Text("Manual rules in LuLu persist until changed or removed.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

@main @MainActor struct LuLuCompanionApp: App {
    @StateObject private var c = Companion()
    var body: some Scene {
        Window("LuLu AI Companion",id:"dashboard") { Dashboard(c:c).frame(minWidth:600,minHeight:500) }
            .defaultSize(width: 1100, height: 580)
        MenuBarExtra { MenuContent(c:c) } label: {
            MenuLabel(c:c)
        }
    }
}
@MainActor struct MenuLabel: View {
    @ObservedObject var c: Companion
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: c.paused ? "shield.slash" : !c.permission ? "exclamationmark.shield" : "checkmark.shield")
            .accessibilityLabel("LuLu AI Companion")
            .onReceive(c.$openRequest.dropFirst()) { _ in
                openWindow(id: "dashboard")
                NSApp.activate(ignoringOtherApps: true)
            }
    }
}

@MainActor struct MenuContent: View {
    @ObservedObject var c: Companion
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("History") {
            c.openReview(nil)
            openWindow(id: "dashboard")
        }
        Button("Settings") {
            c.openSettings()
            openWindow(id: "dashboard")
            NSApp.activate(ignoringOtherApps: true)
        }
        Divider()
        Button("Quit LuLu AI Companion") { NSApp.terminate(nil) }
    }
}
func verdictColor(_ a:Verdict) -> Color { a == .allow ? .green : a == .block ? .red : .orange }
@MainActor struct Dashboard:View {
    @ObservedObject var c:Companion
    @State private var page = "History"
    @State private var query = ""
    @State private var filter = "All"
    @State private var liveID:UUID?
    @State private var auditID:UUID?
    var body:some View {
        VStack(spacing:0) {
            HStack {
                Picker("View", selection: $page) {
                    Text("History").tag("History")
                    if c.requestedReview != nil { Text("Alert").tag("Alert") }
                    Text("Settings").tag("Settings")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.regular)
                .font(.system(size: 13, weight: .medium))
                .fixedSize()
                Spacer()
                monitoringStatusLabel(c.status)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()
            if c.onboarding { Onboarding(c:c) } else if page == "Settings" { SettingsPanel(c:c) } else { activity }
            if !c.notice.isEmpty { Divider(); HStack { Text(c.notice).font(.caption); Spacer(); Button("Dismiss") { c.notice = "" } }.padding(10) }
        }.onAppear { navigate() }.onChange(of:c.openRequest) { _ in navigate() }
    }
    func navigate() {
        page = c.requestedSettings ? "Settings" : c.requestedReview == nil ? "History" : "Alert"
        liveID = c.requestedReview
        auditID = nil
        filter = "All"
        query = ""
    }
    func matches(_ s:String) -> Bool { query.isEmpty || s.localizedCaseInsensitiveContains(query) }
    private func matchesFilter(verdict: Verdict?, isError: Bool) -> Bool {
        switch filter {
        case "Allow": return !isError && verdict == .allow
        case "Review": return !isError && verdict == .review
        case "Block": return !isError && verdict == .block
        case "Error": return isError
        default: return true
        }
    }

    private func liveVerdict(_ alert: LiveAlert) -> Verdict? {
        c.canResearch(alert.connection) ? c.advice[alert.id]?.action : .review
    }

    private func historyVerdict(_ entry: Audit) -> Verdict? {
        entry.advice?.action ?? Verdict(rawValue: entry.action) ?? (entry.action == "recommendation" ? .review : nil)
    }

    var activity:some View {
        VStack(spacing:0) {
            HStack { TextField("Search applications or endpoints",text:$query); Picker("",selection:$filter) { ForEach(["All","Allow","Review","Block","Error"],id:\.self) { Text($0) } }.pickerStyle(.segmented).fixedSize() }.padding(12)
            Divider()
            HSplitView {
                ScrollView { VStack(alignment:.leading,spacing:4) {
                    if page == "Alert" { Text("LIVE ALERTS").font(.caption.bold()).foregroundStyle(.secondary).padding(6); ForEach(c.alerts.filter { matches($0.connection.label) && matchesFilter(verdict: liveVerdict($0), isError: c.researchFailures.contains($0.id)) }) { e in Button { liveID = e.id; auditID = nil } label: { row(e.connection.name,e.connection.endpoint + " · " + e.connection.port,!c.canResearch(e.connection) ? "Local review" : c.researchFailures.contains(e.id) ? "Error" : c.researchStatus(for: e),liveID == e.id, verdict: c.canResearch(e.connection) && !c.researchFailures.contains(e.id) ? c.advice[e.id]?.action : nil) }.buttonStyle(.plain) } }
                    Text("HISTORY").font(.caption.bold()).foregroundStyle(.secondary).padding(6)
                    ForEach(c.history.filter { matches($0.label) && matchesFilter(
                        verdict: historyVerdict($0), isError: $0.action == "error"
                    ) }) { entry in
                        let parts = entry.label.split(separator: " → ", maxSplits: 1)
                        Button {
                            auditID = entry.id
                            liveID = nil
                        } label: {
                            row(
                                parts.first.map(String.init) ?? entry.label,
                                parts.count == 2 ? String(parts[1]) : "",
                                entry.action == "recommendation" ? "Review" : entry.action.capitalized,
                                auditID == entry.id,
                                verdict: entry.action == "error" ? nil : historyVerdict(entry),
                                timestamp: entry.date.formatted(date: .abbreviated, time: .shortened)
                            )
                        }.buttonStyle(.plain)
                    }
                }.padding(8) }.frame(minWidth:210,idealWidth:245)
                ScrollView { VStack(alignment:.leading,spacing:12) {
                    if page == "Alert", let e = c.alerts.first(where:{$0.id == liveID}) { inspector(e) }
                    else if let h = c.history.first(where:{$0.id == auditID}) {
                        Text(h.label).font(.title2.bold())
                        Text(h.date.formatted()).foregroundStyle(.secondary)
                        if let a = h.advice {
                            analysis(a).id(h.id)
                        } else {
                            Text(h.action == "error" ? "Research failed" : h.action.capitalized).font(.headline)
                            Text(h.detail)
                            if h.action == "error", let id = h.alertID {
                                if c.researchFailures.contains(id) {
                                    retryButton(id)
                                } else if c.busy.contains(id) {
                                    ProgressView("Retrying…")
                                } else if c.alerts.contains(where: { $0.id == id }), let advice = c.advice[id] {
                                    analysis(advice)
                                } else {
                                    Text("Retry is available while the LuLu alert is open.").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    else { Text("Select a connection or past decision.").foregroundStyle(.secondary) }
                }.padding(18).frame(maxWidth:.infinity,alignment:.leading) }.frame(minWidth:320)
            }
        }
    }
    func row(_ title:String,_ subtitle:String,_ state:String,_ selected:Bool, verdict: Verdict? = nil, timestamp: String? = nil) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).lineLimit(1).help(title)
                if !subtitle.isEmpty {
                    Text(subtitle).foregroundStyle(.secondary).lineLimit(1).help(subtitle)
                }
                if let timestamp {
                    Text(timestamp).font(.caption).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            if let verdict {
                Text(verdict.rawValue.capitalized)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(verdictColor(verdict))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(verdictColor(verdict).opacity(0.14), in: Capsule())
                    .fixedSize()
            } else {
                Text(state).font(.caption)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Color.accentColor.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
    }
    @ViewBuilder func analysis(_ advice: Advice) -> some View {
        let hasRule = advice.action != .review
        GroupBox("Suggested rule") {
            HStack(alignment: .top, spacing: 18) {
                ruleValue("Verdict", advice.action.rawValue.capitalized, font: .title2, color: verdictColor(advice.action))
                ruleValue("Scope", hasRule ? "Remote Endpoint" : "No suggestion")
                ruleValue("Duration", hasRule ? advice.duration?.label ?? "Once (default)" : "No suggestion")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
        if advice.unverifiedVerdict != nil {
            Label("Unverified · No sources returned", systemImage: "exclamationmark.shield")
                .font(.caption).foregroundStyle(.orange)
        }
        Text(advice.reason).textSelection(.enabled)
        SuggestedRegex(advice: advice)
        if let report = advice.report, !report.sections.isEmpty {
            DisclosureGroup("Evidence and uncertainty") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(report.sections, id: \.0) { section in
                        Text(section.0).font(.headline)
                        Text(section.1).textSelection(.enabled)
                    }
                }.padding(.top, 8)
            }
        }

        DisclosureGroup("Sources") {
            VStack(alignment: .leading, spacing: 8) {
                if advice.sources.isEmpty {
                    Text("No provider-reported sources.").foregroundStyle(.secondary)
                }
                ForEach(advice.sources, id: \.self) { source in
                    if let url = URL(string: source) {
                        Link(url.host ?? source, destination: url).help(source)
                    }
                }
            }.padding(.top, 8)
        }
    }

    private func ruleValue(_ title: String, _ value: String, font: Font = .system(size: 15), color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(font.weight(.semibold)).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func retryButton(_ id: UUID) -> some View {
        Button("Retry research") { c.retryResearch(id) }
            .disabled(!c.canRetryResearch(id))
            .help("Requires automatic research and an available provider.")
    }

    @ViewBuilder func inspector(_ entry: LiveAlert) -> some View {
        let id = entry.id
        let connection = entry.connection
        Text(connection.name).font(.title2.bold())
        Text(connection.endpoint + " · " + connection.port)
            .foregroundStyle(.secondary).textSelection(.enabled)
        Divider()

        if !c.canResearch(connection) {
            Text("Local review").font(.headline)
            Text(entry.localReview ?? "Local evidence is unavailable.")
                .textSelection(.enabled)
            Text("This alert stayed on your Mac. Make the firewall decision in LuLu.")
                .foregroundStyle(.secondary)
        } else if let advice = c.advice[id] {
            if c.researchFailures.contains(id) {
                Text("Research failed").font(.headline)
                Text(advice.reason).textSelection(.enabled)
                retryButton(id)
            } else {
                analysis(advice).id(id)
            }
        } else {
            HStack {
                if c.busy.contains(id) { ProgressView().controlSize(.small) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("AI recommendation").font(.headline)
                    Text(c.researchStatus(for: entry)).foregroundStyle(.secondary)
                }
            }
        }
        Text("Make your firewall decision in LuLu.").foregroundStyle(.secondary)
        Button("Decide later") { liveID = nil }
        DisclosureGroup("Connection details") {
            VStack(alignment: .leading, spacing: 4) {
                Text(connection.ip)
                Text(connection.path)
            }.font(.caption).textSelection(.enabled)
        }
    }

}
@MainActor struct Onboarding:View {
    @ObservedObject var c:Companion
    @State private var step = 0
    @State private var key = ""
    var body:some View { VStack(alignment:.leading,spacing:18) { Text("Step \(step+1) of 3").foregroundStyle(.secondary); Text(["Connect LuLu","Configure AI","Get notified"][step]).font(.largeTitle.bold()); if step == 0 { Text("Grant Accessibility to read LuLu alerts. LuLu remains in control."); Button(c.permission ? "Accessibility granted" : "Grant Accessibility") { c.grant() } } else if step == 1 { Picker("Provider",selection:$c.provider) { ForEach(Provider.allCases) { Text($0.rawValue).tag($0) } }; if c.provider == .chatGPT { PlanSettings(c:c) } else { TextField("Model",text:$c.model); SecureField("API key",text:$key); Button("Save key") { do { try Keychain.save(key,provider:c.provider.rawValue); key = ""; c.notice = "Key saved." } catch { c.notice = error.localizedDescription } } }; Toggle("Automatically research public destinations",isOn:$c.autoResearch); Toggle("Include public IP alerts",isOn:$c.researchPublicIPs).disabled(!c.autoResearch); Text("Cloud research sends app name, hostname and port for hostname alerts, or full process name and public IP for IP alerts. Allow \(c.provider.host):443 in LuLu.").font(.caption) } else { Text("Get AI recommendations and make firewall decisions in LuLu."); Button("Enable notifications") { c.requestNotifications() }; Text(c.notificationStatus); Toggle("Launch at login",isOn:Binding(get:{c.loginEnabled},set:{c.setLogin($0)})) }; Spacer(); HStack { if step > 0 { Button("Back") { step -= 1 } }; Spacer(); Button(step == 2 ? "Finish" : "Continue") { if step == 2 { c.finishOnboarding() } else { step += 1 } }.buttonStyle(.borderedProminent) } }.padding(30).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading) }
}
private func monitoringStatusLabel(_ status: String) -> some View {
    HStack(spacing: 5) {
        if status == "Waiting for LuLu" {
            Circle().fill(.secondary).frame(width: 5, height: 5)
                .accessibilityHidden(true)
        }
        Text(status)
    }
    .font(.system(size: 12))
    .foregroundStyle(.secondary)
}

private let settingsPickerWidth: CGFloat = 200

@MainActor struct SettingsPanel: View {
    @ObservedObject var c: Companion
    @State private var key = ""
    @State private var clear = false
    @State private var showLogs = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsSection("AI Provider") {
                    SettingsRow("Provider") {
                        SettingsMenu("Provider", value: c.provider.rawValue) {
                            Picker("Provider", selection: $c.provider) {
                                ForEach(Provider.allCases) { Text($0.rawValue).tag($0) }
                            }
                            .pickerStyle(.inline)
                        }
                    }
                    if c.provider == .chatGPT {
                        PlanSettings(c: c)
                    } else {
                        apiSettings
                    }
                }

                SettingsSection("Research & Privacy") {
                    SettingsRow("Automatic research") {
                        Toggle("Automatic research", isOn: $c.autoResearch)
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    SettingsRow("Include public IP alerts") {
                        Toggle("Include public IP alerts", isOn: $c.researchPublicIPs)
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                            .disabled(!c.autoResearch)
                    }
                    SettingsNote("Hostname alerts send the app name, hostname, and port. Public IP alerts send the full process name and destination IP. Private destinations stay on your Mac.")
                        .frame(maxWidth: 425, alignment: .leading)
                        .padding(.top, 3)
                    if c.requestCount >= 35 {
                        SettingsNote("\(c.requestCount) of 40 research requests used this session.")
                    }
                }

                SettingsSection("General") {
                    SettingsRow("Launch at login") {
                        Toggle("Launch at login", isOn: Binding(get: { c.loginEnabled }, set: { c.setLogin($0) }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    SettingsRow("Monitoring") {
                        HStack(spacing: 10) {
                            monitoringStatusLabel(c.paused ? "Paused" : c.status == "Monitoring LuLu" ? "Active" : c.status)
                            Button(c.paused ? "Resume" : "Pause") { c.togglePause() }
                        }
                    }
                    SettingsRow("Accessibility") {
                        if c.permission {
                            Label("Granted", systemImage: "checkmark.circle")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                        } else {
                            Button("Grant access…") { c.grant() }
                        }
                    }
                    SettingsRow("Research notifications") {
                        if c.notificationStatus == "Granted" {
                            HStack(spacing: 10) {
                                Text(c.notifyReady ? "On" : "Off").font(.system(size: 12)).foregroundStyle(.secondary)
                                Toggle("Research notifications", isOn: $c.notifyReady)
                                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                        } else if c.notificationStatus == "Not checked" {
                            ProgressView().controlSize(.small)
                                .accessibilityLabel("Checking notification permission")
                        } else {
                            HStack(spacing: 10) {
                                Text("Permission required").font(.system(size: 12)).foregroundStyle(.secondary)
                                Button("Enable…") { c.requestNotifications() }
                            }
                        }
                    }
                }

                SettingsSection("Maintenance") {
                    SettingsRow("Local history") {
                        Button("Clear history…") { clear = true }
                    }
                    SettingsRow("Diagnostics") {
                        Button("View Logs…") { showLogs = true }
                    }
                }

                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text("Version \(version)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary.opacity(0.8))
                }
            }
            .font(.system(size: 13))
            .controlSize(.regular)
            .frame(maxWidth: 532, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .onChange(of: c.provider) { _ in key = "" }
        .onAppear { c.refreshNotificationStatus() }
        .sheet(isPresented: $showLogs) { LogsView() }
        .alert("Clear local history?", isPresented: $clear) {
            Button("Cancel", role: .cancel) {}
            Button("Clear history", role: .destructive) { c.clearHistory() }
        } message: {
            Text("This removes saved activity from the Companion. LuLu rules are kept.")
        }
    }

    private var apiSettings: some View {
        let hasKey = !Keychain.get(c.provider.rawValue).isEmpty
        return VStack(alignment: .leading, spacing: 2) {
            SettingsRow("Model ID") {
                TextField("Model ID", text: $c.model).labelsHidden().frame(maxWidth: 260)
            }
            SettingsRow("API key") {
                SecureField(hasKey ? "Key stored" : "Enter API key", text: $key)
                    .frame(maxWidth: 260)
            }
            HStack {
                Spacer()
                if hasKey {
                    Button("Remove key", role: .destructive) { saveKey("") }
                }
                Button("Save key") { saveKey(key) }.disabled(key.isEmpty)
            }
        }
    }

    private func saveKey(_ value: String) {
        do {
            try Keychain.save(value, provider: c.provider.rawValue)
            key = ""
            c.notice = value.isEmpty ? "Key removed." : "Key saved."
        } catch {
            c.notice = error.localizedDescription
        }
    }
}

private struct SettingsMenu<Content: View>: View {
    let title: String
    let value: String
    @ViewBuilder let content: () -> Content

    init(_ title: String, value: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.value = value
        self.content = content
    }

    var body: some View {
        Menu(content: content) {
            Text(value)
                .lineLimit(1)
                .frame(width: 166, alignment: .leading)
        }
        .menuStyle(.borderedButton)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

private struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Divider()
            VStack(alignment: .leading, spacing: 2) { content }
                .padding(.vertical, 2)
        }
    }
}

private struct SettingsRow<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(.primary)
            Spacer(minLength: 12)
            content
        }
        .frame(minHeight: 28)
    }
}

private struct SettingsNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

@MainActor struct PlanSettings: View {
    @ObservedObject var c: Companion

    private var accountSelection: Binding<String> {
        Binding(get: { c.planAccount }, set: { account in
            guard account != c.planAccount else { return }
            c.planAccount = account
            Task { await c.refreshPlanModels() }
        })
    }

    private var modelSelection: Binding<String> {
        Binding(get: {
            c.planModels.contains { $0.id == c.model } ? c.model : ""
        }, set: { model in
            if !model.isEmpty { c.model = model }
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            SettingsRow("ChatGPT account") {
                if c.planAccounts.count == 1, let account = c.planAccounts.first, account.client == c.planAccount {
                    Text(account.email).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(account.email)
                } else if !c.planAccounts.isEmpty {
                    Picker("ChatGPT account", selection: accountSelection) {
                        Text("Choose account").tag("")
                        ForEach(c.planAccounts) { account in
                            Text(account.email + " · " + String(account.client.suffix(6))).tag(account.client)
                        }
                    }.labelsHidden().frame(width: settingsPickerWidth, alignment: .trailing).disabled(c.planBusy)
                } else {
                    Text("Not signed in").foregroundStyle(.secondary)
                }
            }
            SettingsRow("Model") {
                SettingsMenu("Model", value: c.planModels.first { $0.id == c.model }?.name ?? "—") {
                    Picker("Model", selection: modelSelection) {
                        ForEach(c.planModels) { Text($0.name).tag($0.id) }
                    }
                    .pickerStyle(.inline)
                }
                .disabled(c.planModels.isEmpty || c.planBusy)
            }
            if c.planBusy || c.planAccount.isEmpty || c.planCatalogFailed {
                if !c.planStatus.isEmpty { SettingsNote(c.planStatus) }
                HStack {
                    if c.planBusy {
                        Button("Cancel sign-in") { Task { await ChatGPTPlan.shared.cancelSignIn() } }
                    } else if c.planAccount.isEmpty {
                        Button("Sign in with ChatGPT…") { c.connectPlan(existing: nil) }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button("Reconnect…") { c.connectPlan(existing: c.planAccount) }
                    }
                }
            }
            if !c.planAccount.isEmpty {
                DisclosureGroup("Manage account") {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            accountActions
                            usageLink
                        }.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) { accountActions }
                            usageLink
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
                }
            }
        }
        .onAppear { c.loadPlan() }
    }

    private var accountActions: some View {
        HStack(spacing: 8) {
            Button("Add account…") { c.connectPlan(existing: nil) }
            Button("Refresh models") { Task { await c.refreshPlanModels() } }
            Button("Sign out") { c.disconnectPlan() }
        }
        .buttonStyle(.bordered)
        .disabled(c.planBusy)
    }

    private var usageLink: some View {
        Link(destination: URL(string: "https://chatgpt.com/settings/usage")!) {
            Label {
                Text("Manage")
            } icon: {
                Image(systemName: "arrow.up.right")
            }
            .labelStyle(.titleAndIcon)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Manage ChatGPT usage")
        .help("Opens ChatGPT usage in your browser")
    }

}
