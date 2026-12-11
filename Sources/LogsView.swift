import SwiftUI
import AppKit
import Combine

@MainActor struct LogsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [DiagnosticEvent] = []
    @State private var search = ""
    @State private var level = "All"
    @State private var category = "All"
    @State private var confirmClear = false
    @State private var failed = false
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var filtered: [DiagnosticEvent] { entries.filter { e in (level == "All" || e.level == level) && (category == "All" || e.category == category) && (search.isEmpty || (e.message + " " + e.category).localizedCaseInsensitiveContains(search)) } }
    private func refresh() { entries = Diagnostics.shared.snapshot(); failed = Diagnostics.shared.failed() }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Logs Explorer").font(.title2.bold()); Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction) }
            Text("Local diagnostics · latest 500 events · no credentials or raw request/response bodies").font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField("Search logs", text: $search)
                Picker("Level", selection: $level) { ForEach(["All", "Info", "Warning", "Error"], id: \.self) { Text($0) } }.frame(width: 145)
                Picker("Category", selection: $category) { ForEach(["All", "Research", "Authentication", "LuLu", "Approval", "App"], id: \.self) { Text($0) } }.frame(width: 190)
            }
            if failed { Text("Log storage failed; current events are in memory only.").foregroundStyle(.orange) }
            List(filtered) { e in
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Text(e.date.formatted(date: .abbreviated, time: .standard)).font(.caption.monospacedDigit()); Text(e.level).font(.caption.bold()).foregroundStyle(e.level == "Error" ? Color.red : e.level == "Warning" ? Color.orange : Color.secondary); Text(e.category).font(.caption); Spacer() }
                    Text(e.message).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                }.padding(.vertical, 3)
            }
            HStack { Text("\(filtered.count) of \(entries.count) events").font(.caption).foregroundStyle(.secondary); Spacer(); Button("Copy visible logs") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(filtered.map { "\($0.date.formatted()) [\($0.level)] [\($0.category)] \($0.message)" }.joined(separator: "\n"), forType: .string) }; Button("Clear logs…") { confirmClear = true } }
        }.padding(20).frame(minWidth: 700, minHeight: 460).onAppear { refresh() }.onReceive(timer) { _ in refresh() }.alert("Clear diagnostic logs?", isPresented: $confirmClear) { Button("Cancel", role: .cancel) {}; Button("Clear", role: .destructive) { Diagnostics.shared.clear(); refresh() } }
    }
}
