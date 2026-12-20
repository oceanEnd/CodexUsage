import SwiftUI
import WidgetKit

// Keep the widget and dashboard consistent across system themes.
enum UsageStyle {
    static let ink = Color(red: 0.12, green: 0.22, blue: 0.22)
    static let muted = Color(red: 0.40, green: 0.49, blue: 0.49)
    static let green = Color(red: 0.05, green: 0.58, blue: 0.38)
    static let deepGreen = Color(red: 0.03, green: 0.42, blue: 0.33)
    static let background = Color(red: 0.94, green: 0.97, blue: 0.96)
}

private struct UsageDetails {
    let snapshot: UsageSnapshot?
    let now: Date
    var compact = false
    var expanded = true

    var syncedAt: String? { snapshot.map { UsageDate.reset($0.updatedAt, now: now) } }

    @ViewBuilder var cards: some View {
        let windows = snapshot?.windows ?? []
        if windows.count == 2 {
            let layout = compact || expanded ? AnyLayout(VStackLayout(spacing: compact ? 5 : 16))
                                             : AnyLayout(HStackLayout(spacing: 8))
            layout {
                card(windows[0])
                card(windows[1])
            }
        } else if let window = windows.first {
            SingleQuotaView(window: window, now: now, compact: compact, expanded: expanded)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "gauge.with.dots.needle.0percent").font(.title)
                Text(snapshot == nil ? "Open the app to sync" : "No quota reported")
                    .font(.caption).multilineTextAlignment(.center)
            }.foregroundStyle(UsageStyle.muted).frame(maxWidth: .infinity, minHeight: expanded ? 160 : 64)
        }
    }

    private func card(_ window: UsageWindow) -> some View {
        let icon = (window.windowDurationMins ?? 0) >= 1440 ? "calendar" : "clock"
        let remaining = window.remaining.map { "\($0)%" }
        let reset = window.resetDate.map { UsageDate.reset($0, now: now) }
        let shape = RoundedRectangle(cornerRadius: expanded ? 20 : 13)
        let gradient = [UsageStyle.green, Color(red: 0.28, green: 0.83, blue: 0.57)]
        return VStack(alignment: .leading, spacing: compact ? 2 : (expanded ? 10 : 6)) {
            HStack(spacing: 10) {
                if expanded {
                    Image(systemName: icon).font(.system(size: 23, weight: .semibold))
                        .foregroundStyle(UsageStyle.green).frame(width: 46, height: 46)
                        .background(UsageStyle.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 15))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(window.period).lineLimit(1).minimumScaleFactor(0.7).font(.system(size: expanded ? 27 : (compact ? 15 : 13), weight: .bold, design: .rounded))
                    if expanded { Text("Remaining").font(.caption).foregroundStyle(UsageStyle.muted) }
                }
                Spacer(minLength: 2)
                Text(remaining ?? "—")
                    .font(.system(size: expanded ? 38 : (compact ? 20 : 24), weight: .bold, design: .rounded))
                    .monospacedDigit().foregroundStyle(UsageStyle.green)
            }
            GeometryReader { geometry in
                Capsule().fill(.linearGradient(colors: gradient, startPoint: .leading, endPoint: .trailing))
                    .frame(width: geometry.size.width * Double(window.remaining ?? 0) / 100)
            }.background(UsageStyle.green.opacity(0.10), in: Capsule())
                .frame(height: expanded ? 11 : (compact ? 3 : 7))
                .accessibilityLabel("Remaining").accessibilityValue(remaining ?? String(localized: "No data"))
            HStack(spacing: 4) {
                Image(systemName: "clock").font(.system(size: compact ? 9 : 10))
                Text(reset ?? "—").font(.system(size: compact ? 10 : 11))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
            }.foregroundStyle(UsageStyle.muted)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(reset.map { String(localized: "Resets at \($0)") }
                                    ?? String(localized: "Reset time unavailable"))
        }.padding(expanded ? 17 : (compact ? 0 : 8))
            .background(compact ? .clear : Color.white.opacity(0.9), in: shape)
            .overlay { if expanded { shape.stroke(UsageStyle.green.opacity(0.12), lineWidth: 1) } }
    }

    func syncLabel(_ message: String?) -> some View {
        let healthy = message == nil && UsageDate.isFresh(snapshot, now: now)
        return HStack(spacing: 5) {
            Circle().fill(healthy ? UsageStyle.green : Color.orange).frame(width: 6, height: 6)
            Text(message ?? UsageDate.status(snapshot, now: now))
                .font(.system(size: compact ? 12 : 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
        }.foregroundStyle(UsageStyle.muted)
    }

    var resetBadge: some View {
        let count = snapshot?.resets
        return HStack(spacing: 0) {
            Image(systemName: "sparkles")
            Text("×\(count.map(String.init) ?? "—")")
        }.font(.system(size: compact ? 10 : (expanded ? 12 : 9), weight: .semibold))
            .foregroundStyle(Color(red: 0.55, green: 0.39, blue: 0.08))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(count.map { String(localized: "Available resets \($0)") }
                                ?? String(localized: "Reset count unavailable"))
    }
}

struct UsageDashboard: View {
    var snapshot: UsageSnapshot?
    var loading = false
    var error: String?
    var now = Date()
    var refresh: () -> Void

    var body: some View {
        let details = UsageDetails(snapshot: snapshot, now: now)
        let status = loading ? String(localized: "Syncing…") : error.map { _ in String(localized: "Sync error") }
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "terminal.fill").font(.system(size: 25)).foregroundStyle(UsageStyle.green)
                    .frame(width: 48, height: 48).background(.white, in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("Codex").font(.system(size: 28, weight: .bold, design: .rounded))
                        PlanBadge(plan: snapshot?.plan)
                    }
                    Text("USAGE WINDOWS").font(.system(size: 10, weight: .medium)).tracking(2).foregroundStyle(UsageStyle.muted)
                }
                Spacer()
                Text(now, style: .time).font(.system(size: 16, weight: .medium)).monospacedDigit().foregroundStyle(UsageStyle.muted)
            }
            Divider().overlay(UsageStyle.green.opacity(0.08))
            HStack {
                details.syncLabel(status)
                Spacer()
                Button(action: refresh) {
                    Label("Refresh usage", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                        .font(.system(size: 16, weight: .medium)).frame(width: 34, height: 30)
                }.buttonStyle(.bordered).tint(UsageStyle.green).disabled(loading).help("Refresh usage")
            }
            details.cards
            HStack {
                details.resetBadge
                Spacer()
                Text(details.syncedAt.map { String(localized: "Synced at \($0)") } ?? String(localized: "Waiting for first sync"))
                    .font(.system(size: 10)).foregroundStyle(UsageStyle.muted)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
            Text("Refreshes every minute · Shows remaining usage").font(.system(size: 10)).foregroundStyle(UsageStyle.muted)
        }.padding(22).frame(width: 390).foregroundStyle(UsageStyle.ink).background(UsageStyle.background)
            .environment(\.colorScheme, .light)
    }
}

struct UsageWidgetPanel: View {
    @Environment(\.widgetFamily) private var family
    var snapshot: UsageSnapshot?
    var cached = false
    // Standalone previews can override the WidgetKit family.
    var small: Bool?
    var large: Bool?
    var now = Date()

    var body: some View {
        let small = small ?? (family == .systemSmall)
        let large = large ?? (family == .systemLarge)
        let details = UsageDetails(snapshot: snapshot, now: now, compact: small, expanded: large)
        let sync = details.syncLabel(cached && snapshot != nil ? String(localized: "Cached") : nil)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Image(systemName: "terminal.fill").foregroundStyle(UsageStyle.green)
                        Text("Codex")
                        PlanBadge(plan: snapshot?.plan)
                    }.fixedSize()
                    HStack(spacing: 4) {
                        Text("Codex")
                        PlanBadge(plan: snapshot?.plan)
                    }
                }
                Spacer(minLength: 0)
                if !small { sync }
            }.font(.system(size: 14, weight: .bold, design: .rounded))
            Spacer(minLength: 0)
            details.cards
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                if small { sync } else {
                    Text(details.syncedAt.map { String(localized: "Synced \($0)") } ?? String(localized: "Open the app to sync"))
                        .font(.system(size: 9)).foregroundStyle(UsageStyle.muted)
                }
                Spacer(minLength: 1)
                details.resetBadge
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(UsageStyle.ink).environment(\.colorScheme, .light)
    }
}
