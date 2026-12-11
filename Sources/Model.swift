import AppKit
import SwiftUI
import ApplicationServices
import ServiceManagement
import UserNotifications

@MainActor final class Companion: ObservableObject {
    @Published var alerts:[LiveAlert] = []
    @Published var advice:[UUID:Advice] = [:]
    @Published var busy:Set<UUID> = []
    @Published var history:[Audit] = []
    @Published var status = "Starting…"
    @Published var paused = true
    @Published var notifyReady = true { didSet { UserDefaults.standard.set(notifyReady,forKey:"notifyReady"); syncNotifications() } }
    @Published var notificationStatus = "Not checked"
    @Published var requestedSettings = false
    func openSettings() { requestedSettings = true; requestedReview = nil; openRequest = UUID() }
    @Published var requestedReview:UUID?
    @Published var openRequest = UUID()
    func openReview(_ id:UUID?) { requestedSettings = false; requestedReview = id; openRequest = UUID(); NSApp.activate(ignoringOtherApps:true) }
    @Published var onboarding = !UserDefaults.standard.bool(forKey:"onboardingDone")
    private let notifications = NotificationBridge()
    private let alertPanel = AlertPanelController()
    private var panelTimer: Timer?
    private var announced:Set<UUID> = []
    var pending:[LiveAlert] { alerts }
    @Published var autoResearch = false { didSet { UserDefaults.standard.set(autoResearch,forKey:"autoResearch") } }
    @Published var researchPublicIPs = UserDefaults.standard.object(forKey: "researchPublicIPs") as? Bool ?? true {
        didSet { UserDefaults.standard.set(researchPublicIPs, forKey: "researchPublicIPs") }
    }

    func canResearch(_ connection: Connection) -> Bool {
        connection.researchable || (researchPublicIPs && connection.publicResearchIP != nil)
    }

    @Published var provider:Provider = .openAI { didSet { UserDefaults.standard.set(provider.rawValue,forKey:"provider"); model = UserDefaults.standard.string(forKey:"model.\(provider.rawValue)") ?? provider.defaultModel } }
    @Published var model = Provider.openAI.defaultModel { didSet { UserDefaults.standard.set(model,forKey:"model.\(provider.rawValue)") } }
    @Published var planAccount = UserDefaults.standard.string(forKey:"planAccount") ?? "" { didSet { UserDefaults.standard.set(planAccount,forKey:"planAccount"); planModels = []; catalogAccount = ""; planCatalogFailed = false } }
    @Published var planAccounts:[PlanAccount] = []
    @Published var planModels:[PlanModel] = []
    private var catalogAccount = ""
    var planReady:Bool { !planBusy && catalogAccount == planAccount && !planAccount.isEmpty && planModels.contains(where:{$0.id == model}) }
    @Published var planBusy = false
    @Published var planStatus = ""
    func loadPlan() { Task { planAccounts = await ChatGPTPlan.shared.accounts(); if !planAccount.isEmpty { await refreshPlanModels() } } }
    @Published private(set) var planCatalogFailed = false

    func refreshPlanModels() async {
        let id = planAccount
        planCatalogFailed = false
        planModels = []
        catalogAccount = ""
        guard !id.isEmpty else { return }
        do {
            let list = try await ChatGPTPlan.shared.models(id)
            guard planAccount == id else { return }
            planModels = list
            catalogAccount = id
            if provider == .chatGPT && !list.contains(where: { $0.id == model }) {
                model = list.first?.id ?? ""
            }
            planCatalogFailed = list.isEmpty
            planStatus = list.isEmpty ? "This account returned no models." : "Model catalog loaded."
        } catch {
            guard planAccount == id else { return }
            planCatalogFailed = true
            planStatus = error.localizedDescription
        }
    }
    func connectPlan(existing:String?) { guard !planBusy else { return }; planBusy = true; planStatus = "Complete sign-in in your browser…"; Task { defer { planBusy = false }; do { let id = try await ChatGPTPlan.shared.signIn(existing:existing); planAccounts = await ChatGPTPlan.shared.accounts(); planAccount = id; await refreshPlanModels() } catch { planStatus = error.localizedDescription } } }
    func disconnectPlan() { guard !planBusy else { return }; let id = planAccount; planBusy = true; Task { defer { planBusy = false }; do { try await ChatGPTPlan.shared.signOut(id); planStatus = "Signed out." } catch { planStatus = error.localizedDescription }; planAccounts = await ChatGPTPlan.shared.accounts(); planModels = []; catalogAccount = "" } }
    @Published var loginEnabled = false
    @Published var permission = false
    @Published var unreadable = 0
    @Published var requestCount = 0
    @Published var notice = ""
    private var store:Store?
    private var timer:Timer?
    private var observer:AXObserver?
    private var observerPID:pid_t = 0
    @Published var researchFailures:Set<UUID> = []
    private var lastDiagnosticStatus = ""
    private func logStatus(_ value:String) { if value != lastDiagnosticStatus { lastDiagnosticStatus = value; Diagnostics.shared.add("LuLu",value) } }
    private var cache:[String:Cached] = [:]
    private struct Cached:Codable { let date:Date; let advice:Advice }
    init() {
        let d = UserDefaults.standard
        notifyReady = d.object(forKey:"notifyReady") as? Bool ?? true; autoResearch = d.bool(forKey:"autoResearch")
        provider = Provider(rawValue:d.string(forKey:"provider") ?? "") ?? .openAI
        model = d.string(forKey:"model.\(provider.rawValue)") ?? provider.defaultModel
        do { let s = try Store(); store = s; history = try s.read("history",as:[Audit].self) ?? []; cache = try s.read("research",as:[String:Cached].self) ?? [:] } catch { store = nil; notice = "Local storage unavailable. Automation disabled." }
        loginEnabled = SMAppService.mainApp.status == .enabled
        // Explicit resume on first launch; subsequent launches respect user preference.
        paused = !d.bool(forKey:"running") || store == nil
        timer = Timer.scheduledTimer(withTimeInterval:2.5,repeats:true) { [weak self] _ in Task { @MainActor in self?.scan() } }
        panelTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.alertPanel.update(self)
            }
        }
        Diagnostics.shared.add("App", "Companion started")
        notifications.owner = self
        notifications.configure()
        refreshNotificationStatus()
        if provider == .chatGPT { loadPlan() }
        scan()
    }
    func finishOnboarding() { onboarding = false; UserDefaults.standard.set(true,forKey:"onboardingDone"); if paused { togglePause() } }
    func refreshNotificationStatus() { notifications.center.getNotificationSettings { [weak self] settings in Task { @MainActor in self?.notificationStatus = settings.authorizationStatus == .authorized ? "Granted" : "Not granted"; self?.syncNotifications() } } }
    func requestNotifications() { notifications.center.requestAuthorization(options:[.alert,.sound,.badge]) { [weak self] _,_ in Task { @MainActor in self?.refreshNotificationStatus() } } }
    func syncNotifications() {
        let valid = Set(pending.map(\.id))
        let stale = announced.subtracting(valid)
        notifications.remove(stale); announced.subtract(stale)
        if paused || !notifyReady { notifications.remove(announced); announced.removeAll(); return }
        guard notificationStatus == "Granted" else { return }
        for e in pending where !announced.contains(e.id) {
            guard let a = advice[e.id], !researchFailures.contains(e.id) else { continue }
            announced.insert(e.id); notifications.post(e,a)
        }
    }
    func togglePause() { guard store != nil else { notice = "Storage unavailable."; return }; paused.toggle(); UserDefaults.standard.set(!paused,forKey:"running"); scan() }
    func grant() { _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary); scan() }
    func setLogin(_ enabled:Bool) { do { if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; loginEnabled = SMAppService.mainApp.status == .enabled; if enabled && !loginEnabled { notice = "Approve the login item in System Settings." } } catch { notice = error.localizedDescription } }
    func attachObserver() {
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier:"com.objective-see.lulu.app").first?.processIdentifier ?? 0
        guard pid != observerPID else { return }
        if let old = observer { CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(old),.commonModes) }; observer = nil; observerPID = 0
        guard pid != 0, permission else { return }
        var new:AXObserver?
        let result = AXObserverCreate(pid,{ _,_,_,ref in
            guard let ref = ref else { return }; let object = Unmanaged<Companion>.fromOpaque(ref).takeUnretainedValue()
            Task { @MainActor in object.scan() }
        },&new)
        guard result == .success, let new = new else { return }
        let root = AXUIElementCreateApplication(pid)
        _ = AXObserverAddNotification(new,root,kAXWindowCreatedNotification as CFString,Unmanaged.passUnretained(self).toOpaque())
        CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(new),.commonModes); observer = new; observerPID = pid
    }
    func scan() {
        permission = AXIsProcessTrusted(); guard permission else { status = "Accessibility permission required"; logStatus(status); alerts = []; syncNotifications(); return }
        attachObserver(); guard luluRoot() != nil else { status = "Waiting for LuLu"; logStatus(status); alerts = []; syncNotifications(); return }
        let result = scanAlerts(previous:alerts); let oldIDs = Set(alerts.map(\.id)); let newIDs = Set(result.items.map(\.id)); if oldIDs != newIDs { Diagnostics.shared.add("LuLu", "Alerts detected: \(newIDs.subtracting(oldIDs).count), removed: \(oldIDs.subtracting(newIDs).count)") }; alerts = result.items; unreadable = result.unreadable
        let live = Set(alerts.map(\.id)); researchFailures.formIntersection(live); advice = advice.filter { live.contains($0.key) }
        status = paused ? "Paused · manual review available" : "Monitoring LuLu"
        logStatus(status)
        syncNotifications()
        startNextResearch()
    }

    private var researchQueue: [LiveAlert] {
        pending.filter { canResearch($0.connection) && advice[$0.id] == nil && !busy.contains($0.id) }
    }

    func researchStatus(for entry: LiveAlert) -> String {
        if !canResearch(entry.connection) { return "Local review" }
        if busy.contains(entry.id) { return "Researching…" }
        if paused { return "Research paused" }
        if !autoResearch { return "Automatic research is off" }
        if requestCount >= 40 { return "Session research limit reached" }
        if provider == .chatGPT && !planReady { return "Waiting for ChatGPT configuration" }
        if model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Choose a model in Settings" }
        if busy.isEmpty && provider != .chatGPT && needsAPIKey { return "Check API key in Settings" }
        if let position = researchQueue.firstIndex(where: { $0.id == entry.id }) {
            return "Queued · \(position + 1) of \(researchQueue.count)"
        }
        return "Waiting for research"
    }

    @Published private var needsAPIKey = false

    func canRetryResearch(_ id: UUID) -> Bool {
        !paused && autoResearch && busy.isEmpty && requestCount < 40 &&
        !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (provider != .chatGPT || planReady) &&
        researchFailures.contains(id) && alerts.contains { $0.id == id && canResearch($0.connection) }
    }

    func retryResearch(_ id: UUID) {
        guard canRetryResearch(id) else { return }
        startNextResearch(retrying: id)
    }

    private func startNextResearch(retrying id: UUID? = nil) {
        guard !paused, autoResearch, busy.isEmpty,
              !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let entry = id == nil ? researchQueue.first : alerts.first(where: { $0.id == id }) else { return }
        let connection = entry.connection
        if connection.name == "LuLu AI Companion" {
            advice[entry.id] = .review("Check access to your configured AI provider in LuLu.")
            syncNotifications()
            return
        }
        let p = provider, m = model, account = planAccount
        let key: String
        if p == .chatGPT {
            guard planReady else { return }
            key = ""
        } else {
            key = Keychain.get(p.rawValue)
            needsAPIKey = key.isEmpty
            guard !key.isEmpty else { return }
        }
        let cacheKey = ["rules-v2",p.rawValue,p == .chatGPT ? account : "",m,connection.name,connection.normalizedHost,connection.port].joined(separator:"|")
        if id == nil, let cached = cache[cacheKey], Date().timeIntervalSince(cached.date) < 86400 {
            advice[entry.id] = cached.advice
            syncNotifications()
            return
        }
        guard requestCount < 40 else { return }
        let c = connection
        researchFailures.remove(entry.id)
        advice.removeValue(forKey: entry.id)
        requestCount += 1; busy.insert(entry.id); Diagnostics.shared.add("Research", "Alert \(entry.id.uuidString.prefix(8)) · research started")
        Task {
            defer { busy.remove(entry.id); syncNotifications() }
            do {
                let credential = p == .chatGPT ? try await ChatGPTPlan.shared.token(account) : key
                guard autoResearch, !paused, canResearch(c), provider == p, model == m,
                      p != .chatGPT || planAccount == account,
                      alerts.contains(where: { $0.id == entry.id }) else { return }
                let result = try await ResearchClient.analyze(
                    c, provider: p, model: m, key: credential, allowPublicIP: researchPublicIPs
                )
                if alerts.contains(where: { $0.id == entry.id }) {
                    advice[entry.id] = result
                    recordRecommendation(entry, advice: result)
                }
                cache[cacheKey] = Cached(date: Date(), advice: result)
                cache = cache.filter { Date().timeIntervalSince($0.value.date) < 86400 }
                do { try store?.write("research", cache) }
                catch { notice = "Could not save the research cache." }
            } catch {
                let detail = diagnosticError(error)
                Diagnostics.shared.add("Research", "Alert \(entry.id.uuidString.prefix(8)) · failed: \(detail)", level: "Error")
                if alerts.contains(where: { $0.id == entry.id }) {
                    researchFailures.insert(entry.id)
                    advice[entry.id] = .review(error.localizedDescription)
                }
                recordAudit(Audit(label: entry.connection.label, action: "error",
                                  detail: "Research failed (\(detail)).", alertID: entry.id))
            }
        }
    }
    private func recordRecommendation(_ entry: LiveAlert, advice: Advice) {
        recordAudit(Audit(label: entry.connection.label, action: "recommendation",
                          detail: "AI suggested " + advice.action.rawValue + ".", advice: advice))
    }

    private func recordAudit(_ entry: Audit) {
        history.insert(entry, at: 0)
        history = Array(history.prefix(1000))
        do { try store?.write("history", history) }
        catch { notice = "Could not save research activity to history." }
    }

    func clearHistory() { do { try store?.write("history",[Audit]()); history = [] } catch { notice = error.localizedDescription } }
}
