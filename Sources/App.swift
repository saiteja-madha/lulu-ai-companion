import SwiftUI
import AppKit

@main @MainActor struct LuLuCompanionApp: App {
    @StateObject private var c = Companion()
    var body: some Scene {
        Window("LuLu AI Companion",id:"dashboard") { Dashboard(c:c).frame(minWidth:760,minHeight:500) }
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
            HStack { Image(systemName:"checkmark.shield").font(.title2); Text("LuLu AI Companion").font(.headline); Spacer(); Picker("",selection:$page) { Text("History").tag("History"); if c.requestedReview != nil { Text("Alert").tag("Alert") }; Text("Settings").tag("Settings") }.pickerStyle(.segmented).frame(width:230); Spacer(); Text(c.status).font(.caption).foregroundStyle(.secondary) }.padding(14)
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
    var activity:some View {
        VStack(spacing:0) {
            HStack { TextField("Search applications or endpoints",text:$query); Picker("",selection:$filter) { ForEach(page == "Alert" ? ["All","Pending","Approved","Rejected","Errors"] : ["All","Approved","Rejected","Errors"],id:\.self) { Text($0) } }.pickerStyle(.segmented) }.padding(12)
            Divider()
            HSplitView {
                ScrollView { VStack(alignment:.leading,spacing:4) {
                    if page == "Alert" && (filter == "All" || filter == "Pending") { Text("LIVE ALERTS").font(.caption.bold()).foregroundStyle(.secondary).padding(6); ForEach(c.alerts.filter{ matches($0.connection.label) }) { e in Button { liveID = e.id; auditID = nil } label: { row(e.connection.name,e.connection.endpoint,!e.connection.researchable ? "Local review" : c.advice[e.id]?.modelVerdict.rawValue.capitalized ?? c.researchStatus(for: e),liveID == e.id) }.buttonStyle(.plain) } }
                    if filter != "Pending" { Text("HISTORY").font(.caption.bold()).foregroundStyle(.secondary).padding(6); ForEach(c.history.filter { h in matches(h.label) && (filter == "All" || (filter == "Approved" && ["allow","block"].contains(h.action)) || (filter == "Rejected" && h.action == "rejected") || (filter == "Errors" && h.action == "error")) }) { h in Button { auditID = h.id; liveID = nil } label: { row(h.label,h.date.formatted(date:.abbreviated,time:.shortened),(h.action == "recommendation" ? "AI recommendation" : h.action.capitalized),auditID == h.id) }.buttonStyle(.plain) } }
                }.padding(8) }.frame(minWidth:250,idealWidth:340)
                ScrollView { VStack(alignment:.leading,spacing:12) {
                    if page == "Alert", let e = c.alerts.first(where:{$0.id == liveID}) { inspector(e) }
                    else if let h = c.history.first(where:{$0.id == auditID}) { Text(h.label).font(.title2.bold()); Text(h.date.formatted()); Text(h.action == "recommendation" ? "AI recommendation" : h.action.capitalized).font(.headline); Text(h.detail); if let a = h.advice { analysis(a) } }
                    else { Text("Select a connection or past decision.").foregroundStyle(.secondary) }
                }.padding(18).frame(maxWidth:.infinity,alignment:.leading) }.frame(minWidth:340)
            }
        }
    }
    func row(_ title:String,_ subtitle:String,_ state:String,_ selected:Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).lineLimit(2)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Text(state).font(.caption)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Color.accentColor.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
    }
    @ViewBuilder func analysis(_ advice: Advice) -> some View {
        Text("AI recommendation").font(.headline)
        HStack(alignment: .firstTextBaseline) {
            Text(advice.modelVerdict.rawValue.capitalized).font(.title2.bold())
                .foregroundStyle(verdictColor(advice.modelVerdict))
            Spacer()
            Text(advice.category).font(.caption).foregroundStyle(.secondary)
        }
        if advice.unverifiedVerdict != nil {
            Label("Unverified · No sources returned", systemImage: "exclamationmark.shield")
                .font(.caption).foregroundStyle(.orange)
        }
        Text(advice.reason).lineLimit(3).textSelection(.enabled)

        DisclosureGroup("Reports & sources") {
            VStack(alignment: .leading, spacing: 8) {
                Text(advice.reason).textSelection(.enabled)
                if advice.sources.isEmpty {
                    Text("No provider-reported sources.").foregroundStyle(.secondary)
                }
                ForEach(advice.sources, id: \.self) { source in
                    if let url = URL(string: source) {
                        Link(url.host ?? source, destination: url).help(source)
                    }
                }
                if let regex = advice.regex, !regex.isEmpty {
                    Text("Suggested regex for LuLu").font(.headline)
                    Text(regex).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    Button("Copy regex") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(regex, forType: .string)
                    }
                }
            }.padding(.top, 8)
        }
    }

    @ViewBuilder func inspector(_ entry: LiveAlert) -> some View {
        let id = entry.id
        let connection = entry.connection
        Text(connection.name).font(.title2.bold())
        Text(connection.endpoint + " · " + connection.port)
            .foregroundStyle(.secondary).textSelection(.enabled)
        Divider()

        if !connection.researchable {
            Text("Local review").font(.headline)
            Text("IP-only or private-looking destination. Review this alert in LuLu.")
                .foregroundStyle(.secondary)
        } else if let advice = c.advice[id] {
            if c.researchFailures.contains(id) {
                Text("Research failed").font(.headline)
                Text(advice.reason).textSelection(.enabled)
            } else {
                analysis(advice)
            }
            if advice.modelVerdict != .review {
                GroupBox("Suggested LuLu rule") {
                    Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                        GridRow { Text("Action"); Text(advice.modelVerdict.rawValue.capitalized).bold() }
                        GridRow { Text("Scope"); Text("Remote Endpoint") }
                        GridRow {
                            Text("Endpoint")
                            Text(connection.normalizedHost).textSelection(.enabled)
                        }
                        GridRow {
                            Text("Duration")
                            Text(advice.duration?.label ?? "Once (default)")
                        }
                    }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
                }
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
    var body:some View { VStack(alignment:.leading,spacing:18) { Text("Step \(step+1) of 3").foregroundStyle(.secondary); Text(["Connect LuLu","Configure AI","Get notified"][step]).font(.largeTitle.bold()); if step == 0 { Text("Grant Accessibility to read LuLu alerts. LuLu remains in control."); Button(c.permission ? "Accessibility granted" : "Grant Accessibility") { c.grant() } } else if step == 1 { Picker("Provider",selection:$c.provider) { ForEach(Provider.allCases) { Text($0.rawValue).tag($0) } }; if c.provider == .chatGPT { PlanSettings(c:c) } else { TextField("Model",text:$c.model); SecureField("API key",text:$key); Button("Save key") { do { try Keychain.save(key,provider:c.provider.rawValue); key = ""; c.notice = "Key saved." } catch { c.notice = error.localizedDescription } } }; Toggle("Automatically research public-looking hostnames",isOn:$c.autoResearch); Text("Cloud research sends app name, hostname and port to the provider. Allow \(c.provider.host):443 in LuLu.").font(.caption) } else { Text("Get AI recommendations and make firewall decisions in LuLu."); Button("Enable notifications") { c.requestNotifications() }; Text(c.notificationStatus); Toggle("Launch at login",isOn:Binding(get:{c.loginEnabled},set:{c.setLogin($0)})) }; Spacer(); HStack { if step > 0 { Button("Back") { step -= 1 } }; Spacer(); Button(step == 2 ? "Finish" : "Continue") { if step == 2 { c.finishOnboarding() } else { step += 1 } }.buttonStyle(.borderedProminent) } }.padding(30).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading) }
}
@MainActor struct SettingsPanel:View {
    @ObservedObject var c:Companion
    @State private var key = ""
    @State private var clear = false
    @State private var showLogs = false
    var body:some View { ScrollView { VStack(alignment:.leading,spacing:16) {
        GroupBox("AI provider") { VStack(alignment:.leading,spacing:10) { Picker("Provider",selection:$c.provider) { ForEach(Provider.allCases) { Text($0.rawValue).tag($0) } }; if c.provider == .chatGPT { PlanSettings(c:c) } else { TextField("Model ID",text:$c.model); SecureField("API key",text:$key); HStack { Button("Save key") { do { try Keychain.save(key,provider:c.provider.rawValue); key = ""; c.notice = "Key saved." } catch { c.notice = error.localizedDescription } }; Button("Remove key") { do { try Keychain.save("",provider:c.provider.rawValue); c.notice = "Key removed." } catch { c.notice = error.localizedDescription } }; Spacer(); Text(Keychain.get(c.provider.rawValue).isEmpty ? "Not configured" : "Key stored").font(.caption) } }; Toggle("Automatically research new public-looking hostnames",isOn:$c.autoResearch); Text("Cloud research sends app name, hostname and port. Private-looking names and IP-only endpoints are excluded. Allow \(c.provider.host):443 in LuLu. \(c.requestCount)/40 requests this session.").font(.caption).foregroundStyle(.secondary) }.padding(8) }.onChange(of:c.provider) { _ in key = "" }
        GroupBox("Notifications") { VStack(alignment:.leading,spacing:10) { Toggle("Recommendation ready",isOn:$c.notifyReady); HStack { Text(c.notificationStatus); Spacer(); Button("Enable notifications") { c.requestNotifications() } } }.padding(8).frame(maxWidth:.infinity,alignment:.leading) }
        GroupBox("General & permissions") { VStack(alignment:.leading,spacing:10) { Toggle("Launch at login",isOn:Binding(get:{c.loginEnabled},set:{c.setLogin($0)})); Text("Firewall decisions are made in LuLu"); HStack { Text("Accessibility: \(c.permission ? "Granted" : "Required")"); Spacer(); Button("Grant access") { c.grant() } }; Button(c.paused ? "Resume monitoring" : "Pause monitoring") { c.togglePause() }; Button("Clear activity…") { clear = true }; Text("LuLu rules are not changed by clearing history.").font(.caption).foregroundStyle(.secondary) }.padding(8).frame(maxWidth:.infinity,alignment:.leading) }
        GroupBox("Diagnostics") { HStack { Text("Inspect AI requests, errors and LuLu integration.").font(.caption); Spacer(); Button("Open Logs Explorer") { showLogs = true } }.padding(8) }
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            Text("LuLu AI Companion · \(version)").font(.caption).foregroundStyle(.secondary)
        }
    }.padding(20) }.sheet(isPresented:$showLogs) { LogsView() }.alert("Clear activity?",isPresented:$clear) { Button("Cancel",role:.cancel) {}; Button("Clear",role:.destructive) { c.clearHistory() } } }
}

@MainActor struct PlanSettings:View {
    @ObservedObject var c:Companion
    var body:some View { VStack(alignment:.leading,spacing:10) {
        if !c.planAccounts.isEmpty { Picker("ChatGPT account",selection:$c.planAccount) { Text("Choose account").tag(""); ForEach(c.planAccounts) { a in Text(a.email + " · " + String(a.client.suffix(6))).tag(a.client) } }.disabled(c.planBusy).onChange(of:c.planAccount) { _ in Task { await c.refreshPlanModels() } } }
        HStack { Button("Continue with ChatGPT") { c.connectPlan(existing:c.planAccount.isEmpty ? nil : c.planAccount) }.buttonStyle(.borderedProminent).disabled(c.planBusy); if !c.planAccount.isEmpty { Button("Add account") { c.connectPlan(existing:nil) }.disabled(c.planBusy); Button("Sign out") { c.disconnectPlan() }.disabled(c.planBusy) }; if c.planBusy { Button("Cancel sign-in") { Task { await ChatGPTPlan.shared.cancelSignIn() } } } }
        if !c.planModels.isEmpty { Picker("Model",selection:$c.model) { ForEach(c.planModels) { m in Text(m.name).tag(m.id) } }.disabled(c.planBusy) } else { Text("Sign in and load the account's model catalog.").font(.caption) }
        Button("Refresh models") { Task { await c.refreshPlanModels() } }.disabled(c.planAccount.isEmpty || c.planBusy)
        Text(c.planStatus).font(.caption).foregroundStyle(.secondary)
        Text("Uses your ChatGPT plan limits. Web research depends on the selected model and account. Allow auth.openai.com and api.openai.com in LuLu.").font(.caption).foregroundStyle(.secondary)
        Link("Manage ChatGPT usage",destination:URL(string:"https://chatgpt.com/settings/usage")!)
    }.onAppear { c.loadPlan() } }
}
