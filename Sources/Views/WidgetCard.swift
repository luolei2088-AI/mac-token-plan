import AppKit
import SwiftUI

struct WidgetCard: View {
    @ObservedObject var store: QuotaStore
    @ObservedObject var settings: AppSettings
    var onOpenSettings: () -> Void
    var onOpenStatistics: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text("使用量").font(.headline)
                Spacer()
                Picker("额度显示", selection: $settings.quotaValueMode) {
                    ForEach(QuotaValueMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                .labelsHidden().pickerStyle(.segmented).controlSize(.mini)
                .frame(width: 94)
                .help("切换已用或剩余额度")
                Button(action: { store.refresh() }) {
                    if store.isRefreshing {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .help("刷新所有平台")
            }
            .padding(.bottom, settings.quotaDisplayMode == .compact ? 5 : 8)

            if store.quotas.isEmpty {
                Text(store.isRefreshing ? "正在获取用量…" : "暂无已配置的平台")
                    .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 48)
            } else {
                ForEach(store.quotas) { quota in
                    if quota.id == "deepseek" {
                        DeepSeekProviderSection(quota: quota, settings: settings, store: store,
                                                onOpenStatistics: onOpenStatistics)
                            .id(quota.id)
                    } else {
                        ProviderSection(quota: quota, settings: settings, store: store,
                                        onOpenStatistics: onOpenStatistics)
                            .id(quota.id)
                    }
                    if let index = store.quotas.firstIndex(where: { $0.id == quota.id }),
                       index + 1 < store.quotas.count {
                        let nextID = store.quotas[index + 1].id
                        let isCodexDeepSeekPair = (quota.id == "codex" && nextID == "deepseek")
                            || (quota.id == "deepseek" && nextID == "codex")
                        if settings.quotaDisplayMode != .compact && !isCodexDeepSeekPair {
                            Divider().padding(.leading, 30)
                        }
                    }
                }
            }
            HStack {
                Text(store.lastUpdatedText).font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button("使用统计") { onOpenStatistics() }
                    .font(.caption).buttonStyle(.plain).foregroundStyle(.secondary)
                Button("设置") { onOpenSettings() }
                    .font(.caption).buttonStyle(.plain).foregroundStyle(.secondary)
            }
            .padding(.top, settings.quotaDisplayMode == .compact ? 5 : 8)
        }
        .padding(settings.quotaDisplayMode == .compact ? 8 : 12)
        .frame(minWidth: settings.quotaDisplayMode == .compact ? 224 : 336,
               idealWidth: settings.quotaDisplayMode == .compact ? 224 : 336,
               maxWidth: .infinity, alignment: .topLeading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: settings.cornerRadius))
        .preferredColorScheme(settings.theme.colorScheme)
        .contextMenu {
            Button("刷新") { store.refresh() }
            Button("设置…") { onOpenSettings() }
            Button("统计…") { onOpenStatistics() }
            Divider()
            Button("退出") { NSApp.terminate(nil) }
        }
    }
}

private struct ProviderSection: View {
    let quota: ProviderQuota
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: QuotaStore
    var onOpenStatistics: () -> Void
    @State private var detailRequest = 0

    private var shown: [QuotaBucket] { quota.buckets.filter { settings.shouldShow($0.label) } }
    private var isCodex: Bool { quota.id == "codex" }

    var body: some View {
        providerRow.overlay {
            if ["codex", "antigravity", "deepseek"].contains(quota.id) {
                ProviderPopoverAnchor(providerID: quota.id, store: store,
                    onOpenStatistics: onOpenStatistics, request: detailRequest,
                    headerInset: settings.quotaDisplayMode == .compact ? 3 : 7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            }
        }
    }

    private var providerRow: some View {
        Group {
            if settings.quotaDisplayMode == .compact { compactRow }
            else { detailedRows }
        }
        .padding(.vertical, settings.quotaDisplayMode == .compact ? 3 : 7)
        .contentShape(Rectangle())
        .onTapGesture {
            if isCodex {
                if let url = URL(string: "https://chatgpt.com/") { NSWorkspace.shared.open(url) }
            } else if quota.id == "antigravity" {
                detailRequest += 1
            } else if quota.id == "deepseek",
                  let url = URL(string: "https://platform.deepseek.com/usage") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private var detailedRows: some View {
        VStack(alignment: .leading, spacing: 5) {
            providerHeader
            if shown.isEmpty {
                Text(quota.error == nil ? "暂无可显示额度" : "获取失败")
                    .font(.caption2).foregroundStyle(quota.error == nil ? Color.secondary : Color.red)
            } else if isCodex {
                let accountBuckets = shown.filter { $0.source == "账户" }
                let modelBuckets = shown.filter { $0.source != "账户" }
                if !accountBuckets.isEmpty { quotaGrid(accountBuckets) }
                if !modelBuckets.isEmpty {
                    Divider().padding(.vertical, 3)
                    quotaGrid(modelBuckets)
                    Divider().padding(.vertical, 3)
                }
            } else {
                quotaGrid(shown)
            }
        }
        .padding(.horizontal, 6)
    }

    private func quotaGrid(_ buckets: [QuotaBucket]) -> some View {
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 6)]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 5) {
            ForEach(buckets) { bucket in MiniQuotaCell(bucket: bucket, mode: settings.quotaValueMode) }
        }
    }

    private var compactRow: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                providerIcon
                Text(quota.displayName).font(.subheadline).fontWeight(.medium).lineLimit(1)
                Spacer(minLength: 0)
                if isBalanceOnly {
                    VStack(alignment: .trailing, spacing: 2) {
                        ForEach(shown) { bucket in
                            Text(compactWindow(bucket))
                                .font(.caption2).monospacedDigit().fixedSize()
                        }
                    }
                }
                if quota.error != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2).foregroundStyle(.orange)
                        .help(quota.error ?? "")
                }
            }
            if shown.isEmpty {
                Text(quota.error == nil ? "暂无可显示额度" : "获取失败")
                    .font(.caption2).foregroundStyle(quota.error == nil ? Color.secondary : Color.red)
            } else if !isBalanceOnly {
                ForEach(compactSources, id: \.self) { source in
                    HStack(spacing: 6) {
                        if !source.isEmpty {
                            Text(source).foregroundStyle(.secondary).lineLimit(1)
                                .layoutPriority(1)
                        }
                        Spacer(minLength: 0)
                        ForEach(shown.filter { ($0.source ?? "") == source }.sorted {
                            windowOrder($0.label) < windowOrder($1.label)
                        }) { bucket in
                            Text(compactWindow(bucket))
                                .monospacedDigit().fixedSize()
                        }
                    }
                    .font(.caption2)
                }
            }
        }
        .padding(.horizontal, 2)
    }

    private var isBalanceOnly: Bool {
        !shown.isEmpty && shown.allSatisfy { $0.balanceAmount != nil }
    }

    private var compactSources: [String] {
        shown.reduce(into: [String]()) { sources, bucket in
            let source = bucket.source ?? ""
            if !sources.contains(source) { sources.append(source) }
        }
    }

    private func windowOrder(_ label: String) -> Int {
        label == "5小时" ? 0 : (label == "7天" ? 1 : 2)
    }

    private func compactWindow(_ bucket: QuotaBucket) -> String {
        if bucket.balanceAmount != nil { return bucket.summary(mode: settings.quotaValueMode) }
        let label = bucket.label == "5小时" ? "5h" : (bucket.label == "7天" ? "7d" : bucket.label)
        return "\(label) \(Int((settings.quotaValueMode.fraction(for: bucket) * 100).rounded()))%"
    }

    private var providerHeader: some View {
        HStack(spacing: 7) {
            providerIcon
            Text(quota.displayName).font(.subheadline).fontWeight(.medium).lineLimit(1)
            if isCodex, let plan = store.codexAccount?.planType {
                Text(planTitle(plan)).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 3)
            if quota.error != nil {
                Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
            } else if let reset = earliestReset {
                Text("重置 \(shortCountdown(reset))").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder private var providerIcon: some View {
        Group {
            if isCodex {
                CodexBrandIcon(size: 16)
            } else if quota.id == "antigravity" {
                AntigravityBrandIcon(size: 16)
            } else if quota.id == "deepseek" {
                DeepSeekBrandIcon(size: 16)
            } else {
                Image(systemName: "circle.grid.2x2.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
            .frame(width: 18, height: 18)
    }

    private var earliestReset: Date? { shown.compactMap(\.resetTime).min() }

    private func shortCountdown(_ date: Date) -> String {
        let seconds = max(0, Int(date.timeIntervalSinceNow))
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        if days > 0 { return "\(days)天\(hours)小时" }
        return "\(max(1, seconds / 60))分钟"
    }

    private func planTitle(_ plan: String) -> String {
        let titles: [String: String] = [
            "prolite": "Pro Lite", "promax": "Pro Max", "plus": "Plus",
            "pro": "Pro", "free": "Free", "team": "Team",
        ]
        return titles[plan.lowercased()] ?? plan.capitalized
    }
}

/// All provider details share one presenter, avoiding mixed SwiftUI/AppKit presentation races.
private struct DeepSeekProviderSection: View {
    let quota: ProviderQuota
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: QuotaStore
    var onOpenStatistics: () -> Void
    var body: some View {
        ProviderSection(quota: quota, settings: settings, store: store,
                        onOpenStatistics: onOpenStatistics)
    }
}

private struct ProviderPopoverAnchor: NSViewRepresentable {
    let providerID: String
    let store: QuotaStore
    let onOpenStatistics: () -> Void
    let request: Int
    let headerInset: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator(providerID: providerID, store: store, onOpenStatistics: onOpenStatistics)
    }

    func makeNSView(context: Context) -> HoverTrackingNSView {
        let view = HoverTrackingNSView()
        context.coordinator.attach(view)
        view.onHover = { [weak coordinator = context.coordinator] in coordinator?.anchorHover($0) }
        return view
    }

    func updateNSView(_ view: HoverTrackingNSView, context: Context) {
        let coordinator = context.coordinator
        coordinator.store = store
        coordinator.onOpenStatistics = onOpenStatistics
        coordinator.attach(view)
        coordinator.headerInset = headerInset
        if request != coordinator.request {
            coordinator.request = request
            DispatchQueue.main.async { [weak coordinator] in coordinator?.show(explicit: true) }
        }
    }

    static func dismantleNSView(_ view: HoverTrackingNSView, coordinator: Coordinator) {
        view.onHover = nil
        coordinator.close()
    }

    @MainActor
    final class Coordinator: NSObject {
        private static weak var active: Coordinator?
        let providerID: String
        var store: QuotaStore
        var onOpenStatistics: () -> Void
        var request = 0
        private weak var anchorView: HoverTrackingNSView?
        private var popover: ProviderDetailPanel?
        private var closeTask: DispatchWorkItem?
        private var pointerInAnchor = false
        private var pointerInPopover = false
        var headerInset: CGFloat = 3
        private var dismissedAt: NSPoint?

        init(providerID: String, store: QuotaStore, onOpenStatistics: @escaping () -> Void) {
            self.providerID = providerID
            self.store = store
            self.onOpenStatistics = onOpenStatistics
        }

        func attach(_ view: HoverTrackingNSView) { anchorView = view }

        func anchorHover(_ inside: Bool) {
            guard pointerInAnchor != inside else { return }
            pointerInAnchor = inside
            if inside {
                closeTask?.cancel()
                show()
            } else {
                scheduleClose()
            }
        }

        func show(explicit: Bool = false) {
            guard let anchorView, anchorView.window != nil else { return }
            closeTask?.cancel()
            if explicit { pointerInAnchor = true }
            if popover?.isShown == true { return }
            // Closing or switching can rebuild tracking areas under a stationary pointer.
            if !explicit, let dismissedAt {
                let now = NSEvent.mouseLocation
                guard hypot(now.x - dismissedAt.x, now.y - dismissedAt.y) > 2 else { return }
            }
            Self.active?.close()
            Self.active = self
            closeTask?.cancel()
            pointerInPopover = false
            let popover = ProviderDetailPanel()
            let hover: (Bool) -> Void = { [weak self] in self?.popoverHover($0) }
            let content: AnyView
            switch providerID {
            case "codex":
                content = AnyView(CodexUsagePopover(store: store, onOpenStatistics: onOpenStatistics, onHover: hover))
                if store.codexAccount == nil { store.refreshCodexAccount() }
            case "antigravity":
                content = AnyView(AntigravityUsagePopover(store: store, onOpenStatistics: onOpenStatistics, onHover: hover))
                store.refreshAntigravityDetail()
            default:
                content = AnyView(DeepSeekUsagePopover(store: store, onHover: hover))
                if store.deepSeekAccount == nil { store.refreshDeepSeekAccount() }
            }
            popover.contentViewController = NSHostingController(
                rootView: content.padding(12).background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12)))
            self.popover = popover
            // Keep the arrowless panel aligned with the platform title.
            let height = min(18, anchorView.bounds.height)
            let y = anchorView.isFlipped ? anchorView.bounds.minY + headerInset
                : anchorView.bounds.maxY - headerInset - height
            let titleRect = NSRect(x: anchorView.bounds.minX, y: y,
                                   width: anchorView.bounds.width, height: height)
            popover.show(relativeTo: titleRect, of: anchorView)
        }

        private func scheduleClose() {
            closeTask?.cancel()
            let task = DispatchWorkItem { [weak self] in
                guard let self, !self.pointerInAnchor, !self.pointerInPopover else { return }
                self.close()
            }
            closeTask = task
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: task)
        }

        private func popoverHover(_ inside: Bool) {
            pointerInPopover = inside
            if inside { closeTask?.cancel() } else { scheduleClose() }
        }

        func close() {
            closeTask?.cancel()
            dismissedAt = NSEvent.mouseLocation
            pointerInAnchor = false
            pointerInPopover = false
            let old = popover
            popover = nil
            if Self.active === self { Self.active = nil }
            old?.close()
        }


    }
}

/// A borderless child panel provides public AppKit APIs without a popover arrow.
@MainActor
private final class ProviderDetailPanel: NSPanel {
    private weak var anchor: NSView?
    private var titleRect = NSRect.zero
    private var layoutTimer: Timer?
    var isShown: Bool { isVisible }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { true }

    func show(relativeTo rect: NSRect, of view: NSView) {
        anchor = view
        titleRect = rect
        guard let parent = view.window else { return }
        level = NSWindow.Level(rawValue: parent.level.rawValue + 1)
        updateLayout()
        parent.addChildWindow(self, ordered: .above)
        orderFront(nil)
        layoutTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateLayout() }
        }
    }

    private func updateLayout() {
        guard let anchor, let parent = anchor.window, let screen = parent.screen,
              let view = contentViewController?.view else { close(); return }
        view.layoutSubtreeIfNeeded()
        view.invalidateIntrinsicContentSize()
        let size = view.intrinsicContentSize
        guard size.width > 0, size.height > 0 else { return }
        let target = parent.convertToScreen(anchor.convert(titleRect, to: nil))
        let visible = screen.visibleFrame.insetBy(dx: 6, dy: 6)
        let right = target.maxX + 6
        let x = right + size.width <= visible.maxX ? right : target.minX - size.width - 6
        let frame = NSRect(x: max(visible.minX, min(x, visible.maxX - size.width)),
                           y: max(visible.minY, min(target.maxY, visible.maxY) - size.height),
                           width: size.width, height: size.height)
        if self.frame != frame { setFrame(frame, display: true) }
    }

    override func close() {
        layoutTimer?.invalidate()
        layoutTimer = nil
        parent?.removeChildWindow(self)
        super.close()
    }
}

private struct HoverTrackingView: NSViewRepresentable {
    var onHover: (Bool) -> Void

    func makeNSView(context: Context) -> HoverTrackingNSView {
        let view = HoverTrackingNSView()
        view.onHover = onHover
        return view
    }

    func updateNSView(_ view: HoverTrackingNSView, context: Context) {
        view.onHover = onHover
    }
}

private final class HoverTrackingNSView: NSView {
    var onHover: ((Bool) -> Void)?
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let newArea = NSTrackingArea(rect: bounds,
                                     options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                     owner: self,
                                     userInfo: nil)
        addTrackingArea(newArea)
        area = newArea
    }

    override func mouseEntered(with event: NSEvent) {
        let mouseLocation = NSEvent.mouseLocation
        let frontmostWindow = NSWindow.windowNumber(at: mouseLocation, belowWindowWithWindowNumber: 0)
        let anchorWindow = window?.windowNumber ?? 0
        guard frontmostWindow == anchorWindow else {
            return
        }
        onHover?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHover?(false)
    }
}

private struct MiniQuotaCell: View {
    let bucket: QuotaBucket
    let mode: QuotaValueMode

    var body: some View {
        Group {
            if let amount = bucket.balanceAmount {
                HStack(spacing: 4) {
                    Text(bucket.displayLabel).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 2)
                    Text("\(bucket.currencySymbol)\(String(format: "%.2f", amount))")
                        .font(.caption2).monospacedDigit().lineLimit(1)
                }
            } else {
                HStack(spacing: 4) {
                    Text(bucket.displayLabel).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.14))
                            Capsule().fill(color).frame(width: max(2, geometry.size.width * mode.fraction(for: bucket)))
                        }
                    }
                    .frame(height: 5)
                    Text("\(Int((mode.fraction(for: bucket) * 100).rounded()))%")
                        .font(.caption2).monospacedDigit().fixedSize().frame(minWidth: 30, alignment: .trailing)
                }
            }
        }
        .frame(minHeight: 12)
        .help(bucket.resetTime.map { "\(bucket.displayLabel) · \(DateFormatter.localizedString(from: $0, dateStyle: .short, timeStyle: .short)) 重置" } ?? bucket.displayLabel)
    }

    private var color: Color {
        if bucket.percent >= 0.95 { return .red }
        if bucket.percent >= 0.70 { return .orange }
        return .green
    }
}

private struct AntigravityUsagePopover: View {
    @ObservedObject var store: QuotaStore
    var onOpenStatistics: () -> Void
    var onHover: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                AntigravityBrandIcon(size: 16)
                Text("Antigravity 用量详情").font(.headline)
                Spacer()
                if store.isLoadingAntigravityDetail { ProgressView().controlSize(.small) }
            }
            Text("数据来自本机已登录的 Antigravity").font(.caption2).foregroundStyle(.secondary)
            if let error = store.antigravityDetailError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let snapshot = store.antigravityDetail {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(snapshot.groups) { group in
                        VStack(alignment: .leading, spacing: 7) {
                            Text(group.name).font(.subheadline).fontWeight(.semibold)
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                                ForEach(group.buckets.sorted { rank($0.label) < rank($1.label) }) { bucket in
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(bucket.label)
                                            Spacer()
                                            Text("已用 \(Int((bucket.percent * 100).rounded()))%")
                                            Text("剩余 \(Int(((1 - bucket.percent) * 100).rounded()))%")
                                                .foregroundStyle(.secondary)
                                        }
                                        .font(.caption).monospacedDigit()
                                        ProgressView(value: bucket.percent)
                                            .tint(bucket.percent >= 0.95 ? .red : (bucket.percent >= 0.7 ? .orange : .green))
                                        if let reset = bucket.resetTime {
                                            TimelineView(.periodic(from: .now, by: 60)) { context in
                                                Text(resetText(reset, now: context.date))
                                                    .font(.caption2).foregroundStyle(.secondary)
                                            }
                                            Text(reset, format: .dateTime.month().day().hour().minute())
                                                .font(.caption2).foregroundStyle(.secondary)
                                        } else {
                                            Text("接口未提供重置时间").font(.caption2).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                            if !group.models.isEmpty {
                                Text("共享额度的模型").font(.caption).foregroundStyle(.secondary)
                                Text(group.models.joined(separator: " · "))
                                    .font(.caption).textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let description = group.description {
                                Text(description).font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Text("更新于 \(snapshot.fetchedAt.formatted(date: .omitted, time: .standard))")
                    .font(.caption2).foregroundStyle(.secondary)
            } else if store.isLoadingAntigravityDetail {
                Text("正在读取 Antigravity 详情…").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("使用统计", action: onOpenStatistics)
                Spacer()
                Button("刷新") { store.refreshAntigravityDetail() }
                    .disabled(store.isLoadingAntigravityDetail)
            }
            .font(.caption).buttonStyle(.plain)
        }
        .frame(width: 366, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .overlay {
            HoverTrackingView(onHover: onHover)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
        }
    }

    private func rank(_ label: String) -> Int { label == "5小时" ? 0 : (label == "7天" ? 1 : 2) }

    private func resetText(_ date: Date, now: Date) -> String {
        let minutes = max(0, Int(date.timeIntervalSince(now) / 60))
        if date <= now { return "已到重置时间，刷新查看最新额度" }
        if minutes >= 1440 { return "\(minutes / 1440)天\((minutes % 1440) / 60)小时后重置" }
        return "\(minutes / 60)小时\(minutes % 60)分钟后重置"
    }
}

private struct CodexUsagePopover: View {
    @ObservedObject var store: QuotaStore
    var onOpenStatistics: () -> Void
    var onHover: (Bool) -> Void
    @State private var confirmReset = false
    @State private var selectedResetCard: CodexResetCredit?
    @State private var copiedModelID: String?

    private var snapshot: CodexAccountSnapshot? { store.codexAccount }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
                header
                Divider()
                if let snapshot {
                if let error = store.codexAccountError {
                    Label("刷新失败：\(error)", systemImage: "exclamationmark.triangle")
                        .font(.caption2).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                accountLine(snapshot)
                if let allowed = snapshot.ordinaryUsageAllowed {
                    Label(allowed ? "当前可正常使用" : "当前用量受到限制",
                          systemImage: allowed ? "checkmark.circle" : "exclamationmark.circle")
                        .font(.caption).foregroundStyle(allowed ? Color.secondary : Color.orange)
                }
                rateLimits(snapshot)
                availableModels(snapshot)
                resetCards(snapshot)
                tokenSummary(snapshot)
                } else if let error = store.codexAccountError {
                    Text(error).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在读取 Codex 账户信息…").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let result = store.codexResetResult {
                    Text(result).font(.caption).foregroundStyle(.secondary)
                }
                Divider()
                HStack {
                    Button("使用统计", action: onOpenStatistics)
                    Spacer()
                    Button { store.refreshCodexAccount() } label: { Image(systemName: "arrow.clockwise") }
                        .help("刷新 Codex 信息")
                }
                .font(.caption)
                .buttonStyle(.plain)
        }
        .frame(width: 366, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .overlay {
            HoverTrackingView(onHover: onHover)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
        }
        .confirmationDialog("确认使用此重置卡？", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("立即重置", role: .destructive) {
                guard let credit = selectedResetCard else { return }
                Task { await store.consumeCodexReset(creditID: credit.id) }
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("将使用「\(selectedResetCard?.title ?? "Codex 用量重置")」，消耗这张卡并重置当前符合条件的额度窗口。")
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            CodexBrandIcon(size: 14)
            VStack(alignment: .leading, spacing: 1) {
                Text("Codex").font(.subheadline).fontWeight(.semibold)
                Text(snapshot.map { "更新于 \(DateFormatter.localizedString(from: $0.fetchedAt, dateStyle: .none, timeStyle: .short))" } ?? "账户用量")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    @ViewBuilder private func accountLine(_ snapshot: CodexAccountSnapshot) -> some View {
        HStack(spacing: 4) {
            Text(planTitle(snapshot.planType)).font(.caption).fontWeight(.medium)
            if let email = snapshot.email, !email.isEmpty {
                Text("·").foregroundStyle(.tertiary)
                Text(email).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    @ViewBuilder private func rateLimits(_ snapshot: CodexAccountSnapshot) -> some View {
        let limits = snapshot.allRateLimits
        if !limits.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(limits) { limit in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(limit.limitName ?? sourceTitle(limit.limitId))
                            .font(.caption).fontWeight(.medium).lineLimit(1)
                        if let primary = limit.primary { rateWindow(primary) }
                        if let secondary = limit.secondary { rateWindow(secondary) }
                        if let spend = limit.individualLimit {
                            HStack {
                                Text("额外用量")
                                Spacer()
                                Text("\(spend.used) / \(spend.limit)")
                            }.font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func rateWindow(_ window: CodexRateLimitWindow) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(window.label)
                Spacer()
                Text("\(window.usedPercent)%")
                if let date = window.resetDate {
                    Text("重置 \(shortCountdown(date))").foregroundStyle(.secondary)
                }
            }
            .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.14))
                    Capsule().fill(window.usedPercent >= 95 ? Color.red : (window.usedPercent >= 70 ? .orange : .green))
                        .frame(width: max(2, geometry.size.width * min(1, max(0, Double(window.usedPercent) / 100))))
                }
            }
            .frame(height: 6)
        }
    }

    @ViewBuilder private func resetCards(_ snapshot: CodexAccountSnapshot) -> some View {
        let resetCards = snapshot.rateLimitResetCredits?.credits?.filter { $0.status == "available" } ?? []
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("用量重置卡").font(.caption).fontWeight(.medium)
                Spacer()
                Text("可用 \(snapshot.resetCreditCount) 张").font(.caption).foregroundStyle(.secondary)
            }
            if resetCards.isEmpty && snapshot.resetCreditCount == 0 {
                Text("暂无可用重置卡").font(.caption2).foregroundStyle(.secondary)
            } else if !resetCards.isEmpty {
                ForEach(resetCards) { credit in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(credit.title ?? "Codex 用量重置")
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Text(credit.expiryDate.map { "有效至 \(DateFormatter.localizedString(from: $0, dateStyle: .short, timeStyle: .none))" } ?? "无到期时间")
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Button(store.isConsumingCodexReset ? "重置中…" : "使用") {
                            selectedResetCard = credit
                            confirmReset = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(store.isConsumingCodexReset)
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("重置卡详情暂不可用").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func tokenSummary(_ snapshot: CodexAccountSnapshot) -> some View {
        if let summary = snapshot.usage?.summary {
            VStack(alignment: .leading, spacing: 3) {
                if let lifetime = summary.lifetimeTokens {
                    Text("累计 \(lifetime.formatted()) tokens").font(.caption2).foregroundStyle(.secondary)
                }
                if let peak = summary.peakDailyTokens {
                    Text("单日峰值 \(peak.formatted()) tokens").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private func availableModels(_ snapshot: CodexAccountSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("当前可用模型").font(.caption).fontWeight(.medium)
                Spacer()
                Text("\(snapshot.models.count) 个").font(.caption2).foregroundStyle(.secondary)
            }
            if snapshot.models.isEmpty {
                Text(snapshot.modelsError.map { "暂时无法读取：\($0)" } ?? "当前没有可显示的模型")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(snapshot.models) { model in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Button { copyModelName(model.model) } label: {
                                HStack(spacing: 4) {
                                    Text(model.displayName).font(.caption2).fontWeight(.medium).lineLimit(1)
                                    if copiedModelID == model.model {
                                        Text("已复制").font(.system(size: 9)).foregroundStyle(.secondary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("点击复制模型名称")
                            if model.isDefault {
                                Text("默认").font(.system(size: 9)).foregroundStyle(.secondary)
                            }
                        }
                        Text(model.model).font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
                        if !model.supportedReasoningEfforts.isEmpty {
                            Text("推理：\(model.supportedReasoningEfforts.map(\.reasoningEffort).joined(separator: "、"))")
                                .font(.system(size: 9)).foregroundStyle(.tertiary).lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    private func copyModelName(_ name: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(name, forType: .string)
        copiedModelID = name
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copiedModelID == name { copiedModelID = nil }
        }
    }

    private func sourceTitle(_ source: String?) -> String {
        if source == "codex" { return "账户额度" }
        return source ?? "Codex 额度"
    }

    private func planTitle(_ plan: String?) -> String {
        guard let plan else { return "Codex 订阅" }
        let titles: [String: String] = [
            "prolite": "Pro Lite", "promax": "Pro Max", "plus": "Plus",
            "pro": "Pro", "free": "Free", "team": "Team",
        ]
        return titles[plan.lowercased()] ?? plan.capitalized
    }

    private func shortCountdown(_ date: Date) -> String {
        let seconds = max(0, Int(date.timeIntervalSinceNow))
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        if days > 0 { return "\(days)天\(hours)小时" }
        return "\(max(1, seconds / 60))分钟"
    }
}

private struct DeepSeekUsagePopover: View {
    @ObservedObject var store: QuotaStore
    var onHover: (Bool) -> Void
    @State private var copiedModelID: String?

    private var snapshot: DeepSeekAccountSnapshot? { store.deepSeekAccount }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                DeepSeekBrandIcon(size: 15)
                VStack(alignment: .leading, spacing: 1) {
                    Text("DeepSeek").font(.subheadline).fontWeight(.semibold)
                    Text(snapshot.map { "更新于 \(DateFormatter.localizedString(from: $0.fetchedAt, dateStyle: .none, timeStyle: .short))" } ?? "账户与模型")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider()
            if let snapshot {
                if let error = store.deepSeekAccountError {
                    Label("刷新失败：\(error)", systemImage: "exclamationmark.triangle")
                        .font(.caption2).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                if let available = snapshot.isAvailable {
                    Label(available ? "账户可正常调用" : "账户余额不足，暂不可调用",
                          systemImage: available ? "checkmark.circle" : "exclamationmark.circle")
                        .font(.caption).foregroundStyle(available ? Color.secondary : Color.orange)
                }
                balanceDetails(snapshot)
                modelDetails(snapshot)
            } else if let error = store.deepSeekAccountError {
                Text(error).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在读取账户与模型信息…").font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack {
                Button("打开用量页面") {
                    if let url = URL(string: "https://platform.deepseek.com/usage") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.plain)
                .font(.caption)
                Spacer()
                Button { store.refreshDeepSeekAccount() } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .help("刷新 DeepSeek 账户与模型")
            }
        }
        .frame(width: 340, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .overlay {
            HoverTrackingView(onHover: onHover)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder private func balanceDetails(_ snapshot: DeepSeekAccountSnapshot) -> some View {
        if snapshot.balanceInfos.isEmpty {
            Text("暂无余额数据").font(.caption2).foregroundStyle(.secondary)
        } else {
            ForEach(snapshot.balanceInfos) { balance in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(balance.currency.map { "\($0) 余额" } ?? "余额")
                            .font(.caption).fontWeight(.medium)
                        Spacer()
                        Text(money(balance.totalBalance, currency: balance.currency))
                            .font(.caption).monospacedDigit()
                    }
                    HStack {
                        Text("充值 \(money(balance.toppedUpBalance, currency: balance.currency))")
                        Spacer()
                        Text("赠金 \(money(balance.grantedBalance, currency: balance.currency))")
                    }
                    .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
    }

    @ViewBuilder private func modelDetails(_ snapshot: DeepSeekAccountSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("当前可用模型").font(.caption).fontWeight(.medium)
                Spacer()
                Text("\(snapshot.models.count) 个").font(.caption2).foregroundStyle(.secondary)
            }
            if snapshot.models.isEmpty {
                Text(snapshot.modelsError ?? "暂无可用模型")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(snapshot.models) { model in
                    VStack(alignment: .leading, spacing: 2) {
                        Button { copyModelName(model.modelID) } label: {
                            HStack(spacing: 4) {
                                Text(model.name ?? model.modelID).font(.caption2).fontWeight(.medium)
                                if copiedModelID == model.modelID {
                                    Text("已复制").font(.system(size: 9)).foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("点击复制模型名称")
                        Text(model.modelID).font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.secondary).lineLimit(1)
                        HStack(spacing: 8) {
                            if let context = model.contextWindow { Text("上下文 \(context.formatted())") }
                            if let output = model.maxOutputTokens { Text("最大输出 \(output.formatted())") }
                        }
                        .font(.system(size: 9)).foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    private func copyModelName(_ name: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(name, forType: .string)
        copiedModelID = name
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copiedModelID == name { copiedModelID = nil }
        }
    }

    private func money(_ value: String?, currency: String?) -> String {
        let symbol = currency == "USD" ? "$" : (currency == "CNY" ? "¥" : "")
        guard let value else { return "—" }
        return "\(symbol)\(value)"
    }
}
