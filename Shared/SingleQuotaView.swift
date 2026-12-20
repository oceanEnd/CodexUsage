import SwiftUI

extension UsageWindow {
    var period: String {
        guard let minutes = windowDurationMins else { return String(localized: "Quota") }
        switch minutes {
        case Self.weeklyMinutes: return String(localized: "Weekly")
        case Self.shortMinutes: return String(localized: "5h")
        case 1440: return String(localized: "Daily")
        case let m where m.isMultiple(of: 1440): return String(localized: "\(m / 1440) days")
        case let m where m.isMultiple(of: 60): return String(localized: "\(m / 60)h")
        default: return String(localized: "\(minutes) min")
        }
    }
}

struct PlanBadge: View {
    let plan: UsagePlan?

    var body: some View {
        if let plan {
            Text(plan.displayName)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(UsageStyle.deepGreen).lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(UsageStyle.green.opacity(0.12), in: Capsule())
                .accessibilityLabel(Text("Plan: \(plan.displayName)"))
        }
    }
}

struct SingleQuotaView: View {
    let window: UsageWindow
    let now: Date
    let compact: Bool
    let expanded: Bool

    private var reset: String? { window.resetDate.map { UsageDate.reset($0, now: now) } }

    private var title: String {
        switch window.windowDurationMins {
        case UsageWindow.weeklyMinutes: return String(localized: "Weekly quota")
        case UsageWindow.shortMinutes: return String(localized: "5-hour quota")
        default: return window.period
        }
    }

    private func dial(_ size: CGFloat) -> some View {
        let remaining = window.remaining ?? 0
        let width = size * 0.092
        let start = Color(red: 0.03, green: 0.51, blue: 0.42)
        let end = Color(red: 0.27, green: 0.83, blue: 0.56)
        let progress = CGFloat(remaining) / 100
        return ZStack {
            Circle().stroke(UsageStyle.green.opacity(0.12), lineWidth: width)
            // A round cap would visually fill the gap just below 100%.
            if remaining > 0 {
                Circle().trim(from: 0, to: progress)
                    .stroke(AngularGradient(colors: [start, end], center: .center, startAngle: .zero, endAngle: .degrees(360 * progress)),
                            style: StrokeStyle(lineWidth: width, lineCap: remaining > 96 ? .butt : .round))
                    .rotationEffect(.degrees(-90))
            }
            if expanded {
                ForEach(0..<60) { tick in
                    let major = tick.isMultiple(of: 5)
                    Capsule().fill(UsageStyle.green.opacity(major ? 0.53 : 0.22))
                        .frame(width: major ? 2 : 1, height: major ? 7 : 4)
                        .offset(y: -size * 0.34).rotationEffect(.degrees(Double(tick) * 6))
                }
            }
            VStack(spacing: 0) {
                Text("\(remaining)%")
                    .font(.system(size: size * (expanded || remaining == 100 ? 0.22 : 0.26), weight: .bold, design: .rounded))
                    .monospacedDigit().foregroundStyle(UsageStyle.ink)
                Text("Remaining").font(.system(size: expanded ? 13 : 9, weight: .medium))
                    .foregroundStyle(UsageStyle.muted)
            }
        }
        .padding(width / 2).frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Remaining").accessibilityValue("\(remaining)%")
    }

    private var resetLabel: some View {
        Label(reset ?? String(localized: "Reset time unavailable"), systemImage: "clock.arrow.circlepath")
            .font(.system(size: expanded ? 14 : (compact ? 10 : 12), weight: .medium))
            .foregroundStyle(UsageStyle.deepGreen).lineLimit(1).minimumScaleFactor(0.78)
            .accessibilityLabel(reset.map { String(localized: "Resets at \($0)") } ?? String(localized: "Reset time unavailable"))
    }

    var body: some View {
        if compact {
            VStack(spacing: 3) {
                dial(80)
                HStack(spacing: 4) {
                    Text(window.period).font(.system(size: 10, weight: .bold))
                    resetLabel
                }.lineLimit(1).minimumScaleFactor(0.75)
            }.frame(maxWidth: .infinity)
        } else if expanded {
            VStack(spacing: 12) {
                Text(title).font(.system(size: 20, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                dial(178)
                HStack(spacing: 8) {
                    if reset != nil { Text("Next reset").font(.caption).foregroundStyle(UsageStyle.muted) }
                    resetLabel
                }
            }
            .padding(.vertical, 14).frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 20))
        } else {
            HStack(spacing: 22) {
                dial(82)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 20, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                    if let date = window.resetDate {
                        HStack(spacing: 4) {
                            Text("Next reset")
                            Text("·")
                            Text(date, format: .dateTime.weekday(.wide))
                        }.font(.system(size: 11)).foregroundStyle(UsageStyle.muted).lineLimit(1)
                    }
                    resetLabel
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18).padding(.vertical, 6)
            .background(.white.opacity(0.91), in: RoundedRectangle(cornerRadius: 16))
        }
    }
}
