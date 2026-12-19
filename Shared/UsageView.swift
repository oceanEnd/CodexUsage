import SwiftUI

// Keep the widget and dashboard consistent across system themes.
enum UsageStyle {
    static let ink = Color(red: 0.12, green: 0.22, blue: 0.22)
    static let muted = Color(red: 0.40, green: 0.49, blue: 0.49)
    static let green = Color(red: 0.05, green: 0.58, blue: 0.38)
    static let background = Color(red: 0.94, green: 0.97, blue: 0.96)
}

struct QuotaView: View {
    let title: String
    let window: UsageWindow?
    var compact = false
    var expanded = false
    var now = Date()

    private var remaining: String? { window?.remaining.map { "\($0)%" } }
    private var resetTime: String? { window?.resetDate.map { UsageDate.reset($0, now: now) } }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 2 : (expanded ? 10 : 6)) {
            HStack(spacing: 10) {
                if expanded {
                    Image(systemName: title == "5h" ? "clock" : "calendar")
                        .font(.system(size: 23, weight: .semibold))
                        .foregroundStyle(UsageStyle.green)
                        .frame(width: 46, height: 46)
                        .background(UsageStyle.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 15))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: expanded ? 27 : (compact ? 15 : 13), weight: .bold, design: .rounded))
                    if expanded { Text(String(localized: "Remaining")).font(.caption).foregroundStyle(UsageStyle.muted) }
                }
                Spacer(minLength: 2)
                Text(remaining ?? "—")
                    .font(.system(size: expanded ? 38 : (compact ? 20 : 24), weight: .bold, design: .rounded))
                    .monospacedDigit().foregroundStyle(UsageStyle.green)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(UsageStyle.green.opacity(0.10))
                    Capsule().fill(LinearGradient(colors: [UsageStyle.green, Color(red: 0.28, green: 0.83, blue: 0.57)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: geometry.size.width * Double(window?.remaining ?? 0) / 100)
                }
            }.frame(height: expanded ? 11 : (compact ? 3 : 7))
                .accessibilityLabel(String(localized: "Remaining"))
                .accessibilityValue(remaining ?? String(localized: "No data"))
            HStack(spacing: 4) {
                Image(systemName: "clock").font(.system(size: compact ? 9 : 10))
                Text(resetTime ?? "—")
                    .font(.system(size: compact ? 10 : 11)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
            }.foregroundStyle(UsageStyle.muted)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(resetTime.map { String(localized: "Resets at \($0)") } ?? String(localized: "Reset time unavailable"))
        }
        .foregroundStyle(UsageStyle.ink)
        .padding(expanded ? 17 : (compact ? 0 : 8))
        .background(expanded || !compact ? Color.white.opacity(0.9) : .clear, in: RoundedRectangle(cornerRadius: expanded ? 20 : 13))
        .overlay { if expanded { RoundedRectangle(cornerRadius: 20).stroke(UsageStyle.green.opacity(0.12), lineWidth: 1) } }
    }
}

struct SyncLabel: View {
    var text: String
    var healthy: Bool
    var fontSize: CGFloat = 11
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(healthy ? UsageStyle.green : Color.orange).frame(width: 6, height: 6)
            Text(text).font(.system(size: fontSize, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.8)
        }.foregroundStyle(UsageStyle.muted)
    }
}

struct ResetBadge: View {
    var count: Int?
    var compact = false
    var fontSize: CGFloat? = nil
    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "sparkles")
            Text("×\(count.map(String.init) ?? "—")")
        }
        .accessibilityElement(children: .ignore)
        .font(.system(size: fontSize ?? (compact ? 9 : 12), weight: .semibold))
        .foregroundStyle(Color(red: 0.55, green: 0.39, blue: 0.08))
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

    private var status: String {
        if loading { return String(localized: "Syncing…") }
        if error != nil { return String(localized: "Sync error") }
        return UsageDate.status(snapshot, now: now)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "terminal.fill").font(.system(size: 25)).foregroundStyle(UsageStyle.green)
                    .frame(width: 48, height: 48).background(.white, in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Codex").font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("USAGE WINDOWS").font(.system(size: 10, weight: .medium)).tracking(2).foregroundStyle(UsageStyle.muted)
                }
                Spacer()
                Text(now, style: .time).font(.system(size: 16, weight: .medium)).monospacedDigit().foregroundStyle(UsageStyle.muted)
            }
            Divider().overlay(UsageStyle.green.opacity(0.08))
            HStack {
                SyncLabel(text: status, healthy: !loading && error == nil && UsageDate.isFresh(snapshot, now: now))
                Spacer()
                Button(action: refresh) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 16, weight: .medium))
                        .frame(width: 34, height: 30)
                }.buttonStyle(.bordered).tint(UsageStyle.green).disabled(loading).help(String(localized: "Refresh usage"))
                    .accessibilityLabel(String(localized: "Refresh usage"))
            }
            QuotaView(title: "5h", window: snapshot?.short, expanded: true, now: now)
            QuotaView(title: "Week", window: snapshot?.weekly, expanded: true, now: now)
            HStack {
                ResetBadge(count: snapshot?.resets)
                Spacer()
                Text(snapshot.map { String(localized: "Synced at \(UsageDate.reset($0.updatedAt, now: now))") } ?? String(localized: "Waiting for first sync"))
                    .font(.system(size: 10)).foregroundStyle(UsageStyle.muted)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
            Text(String(localized: "Refreshes every minute · Shows remaining usage")).font(.system(size: 10)).foregroundStyle(UsageStyle.muted)
        }.padding(22).frame(width: 390).foregroundStyle(UsageStyle.ink).background(UsageStyle.background)
            .environment(\.colorScheme, .light)
    }
}

struct UsageWidgetPanel: View {
    var snapshot: UsageSnapshot?
    var cached = false
    var small = false
    var large = false
    var now = Date()

    private var syncLabel: some View {
        SyncLabel(
            text: cached && snapshot != nil ? String(localized: "Cached") : UsageDate.status(snapshot, now: now),
            healthy: !cached && UsageDate.isFresh(snapshot, now: now),
            fontSize: small ? 12 : 11
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: small ? 5 : 8) {
            HStack(spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "terminal.fill")
                        .foregroundStyle(UsageStyle.green)
                    Text("Codex")
                }.font(.system(size: 14, weight: .bold, design: .rounded))
                Spacer(minLength: 2)
                if !small { syncLabel }
            }
            Spacer(minLength: 0)
            if small || large {
                QuotaView(title: "5h", window: snapshot?.short, compact: small, expanded: large, now: now)
                QuotaView(title: "Week", window: snapshot?.weekly, compact: small, expanded: large, now: now)
            } else {
                HStack(spacing: 8) {
                    QuotaView(title: "5h", window: snapshot?.short, now: now)
                    QuotaView(title: "Week", window: snapshot?.weekly, now: now)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                if small {
                    syncLabel
                } else {
                    Text(snapshot.map { String(localized: "Synced \(UsageDate.reset($0.updatedAt, now: now))") }
                         ?? String(localized: "Open the app to sync"))
                        .font(.system(size: 9)).foregroundStyle(UsageStyle.muted)
                }
                Spacer(minLength: 1)
                ResetBadge(count: snapshot?.resets, compact: !large, fontSize: small ? 10 : nil)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(UsageStyle.ink).environment(\.colorScheme, .light)
    }
}
