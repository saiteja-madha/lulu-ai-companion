import AppKit
import SwiftUI

@MainActor
final class AlertPanelController {
    private var panel: NSPanel?
    private var alertID: UUID?
    private var geometry: NotchGeometry?

    func update(_ companion: Companion) {
        guard companion.permission, !companion.onboarding,
              let alert = focusedLuLuAlert(in: companion.alerts),
              let screen = screen(for: luLuAlertFrame(alert.window)) else {
            hide()
            return
        }

        let layout = NotchGeometry(screen: screen)
        let panel = panel ?? makePanel()
        if alertID != alert.id || geometry != layout {
            alertID = alert.id
            geometry = layout
            let hostingController = NSHostingController(rootView: AlertNotchView(
                companion: companion, alert: alert, layout: layout
            ))
            hostingController.sizingOptions = []
            panel.contentViewController = hostingController
        }
        positionPanel()
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        self.panel = panel
        return panel
    }

    private func hide() {
        guard alertID != nil else { return }
        panel?.orderOut(nil)
        panel?.contentViewController = nil
        alertID = nil
    }

    private func positionPanel() {
        guard let panel, let geometry,
              let hostingController = panel.contentViewController as? NSHostingController<AlertNotchView> else { return }
        let contentSize = hostingController.sizeThatFits(in: CGSize(width: geometry.width, height: 10_000))
        let height = ceil(contentSize.height)
        let frame = CGRect(x: geometry.center - geometry.width / 2, y: geometry.top - height,
                           width: geometry.width, height: height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    private func screen(for alert: CGRect?) -> NSScreen? {
        alert.flatMap { alert in
            NSScreen.screens.first { $0.frame.contains(CGPoint(x: alert.midX, y: alert.midY)) }
        } ?? NSScreen.main
    }
}

private struct NotchGeometry: Equatable {
    let center: CGFloat
    let top: CGFloat
    let gap: CGFloat
    let headerHeight: CGFloat

    var width: CGFloat { max(464, gap + 208) }
    var wingWidth: CGFloat { (width - gap) / 2 }

    init(screen: NSScreen) {
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           right.minX > left.maxX {
            center = (left.maxX + right.minX) / 2
            top = screen.frame.maxY
            gap = right.minX - left.maxX
            headerHeight = max(34, screen.safeAreaInsets.top + 5)
        } else {
            center = screen.visibleFrame.midX
            top = screen.frame.maxY
            gap = 32
            headerHeight = 34
        }
    }
}

private struct NotchShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.height < 60 ? 15 : 29, rect.height / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY),
                          control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - radius),
                          control: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

@MainActor
private struct AlertNotchView: View {
    private let horizontalInset: CGFloat = 22

    @ObservedObject var companion: Companion
    let alert: LiveAlert
    let layout: NotchGeometry
    @State private var showsReport = false

    private var advice: Advice? { companion.advice[alert.id] }
    private var status: String {
        if companion.researchFailures.contains(alert.id) { return "Failed" }
        if let advice { return advice.action.rawValue.capitalized }
        if companion.busy.contains(alert.id) { return "Researching…" }
        if !companion.canResearch(alert.connection) { return "Review" }
        return companion.researchStatus(for: alert).hasPrefix("Queued") ? "Queued" : "Waiting"
    }
    private var statusColor: Color {
        if companion.researchFailures.contains(alert.id) { return .orange }
        return advice.map { verdictColor($0.action) } ?? .secondary
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 4) {
                    Image(systemName: "sparkle")
                    Text(alert.connection.name).lineLimit(1)
                }
                .padding(.leading, horizontalInset)
                .frame(width: layout.wingWidth, alignment: .leading)
                Color.clear.frame(width: layout.gap)
                Text(status)
                    .lineLimit(1)
                    .foregroundStyle(statusColor)
                    .padding(.trailing, horizontalInset)
                    .frame(width: layout.wingWidth, alignment: .trailing)
            }
            .font(.system(size: 13, weight: .medium))
            .frame(height: layout.headerHeight)
            .accessibilityElement(children: .combine)

            details
        }
        .frame(width: layout.width, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .background(.black, in: NotchShape())
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(alert.connection.endpoint + " · " + alert.connection.port)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let advice {
                Text(advice.reason)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(advice.reason)
                if advice.action != .review {
                    Divider()
                    HStack {
                        ruleDetail("Suggested scope", "Remote Endpoint")
                        ruleDetail("Suggested duration", advice.duration?.label ?? "Once (default)")
                    }
                    SuggestedRegex(advice: advice, compact: true)
                }
                Divider()
                HStack {
                    if advice.sources.isEmpty {
                        Label("No supporting sources returned", systemImage: "info.circle")
                            .foregroundStyle(.secondary)
                    } else if let source = advice.sources.first, let url = URL(string: source) {
                        Link(url.host ?? source, destination: url).help(source)
                    }
                    Spacer(minLength: 8)
                    Button {
                        showsReport.toggle()
                    } label: {
                        Label("Full report", systemImage: "arrow.up.right")
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showsReport, arrowEdge: .bottom) {
                        report(advice)
                    }
                }
            } else if !companion.canResearch(alert.connection), let evidence = alert.localReview {
                Text(evidence)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(companion.researchStatus(for: alert))
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, horizontalInset)
        .padding(.bottom, 12)
        .frame(width: layout.width, alignment: .topLeading)
    }

    private func ruleDetail(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).foregroundStyle(.secondary)
            Text(value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func report(_ advice: Advice) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Full report").font(.headline)
                SuggestedRegex(advice: advice)
                Text(advice.reason).textSelection(.enabled)
                if let report = advice.report {
                    ForEach(report.sections, id: \.0) { section in
                        Text(section.0).font(.headline)
                        Text(section.1).textSelection(.enabled)
                    }
                }
                if advice.sources.isEmpty {
                    Text("No supporting sources returned.").foregroundStyle(.secondary)
                }
                ForEach(advice.sources, id: \.self) { source in
                    if let url = URL(string: source) {
                        Link(source, destination: url)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .frame(width: 380, height: 220)
    }
}
