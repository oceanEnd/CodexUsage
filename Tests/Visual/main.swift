import AppKit
import SwiftUI

@MainActor func render(_ view: some View, to path: String) throws {
    let renderer = ImageRenderer(content: view
        .environment(\.locale, Locale.current)
        .environment(\.colorScheme, .light))
    renderer.scale = 2
    guard let image = renderer.cgImage,
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw CocoaError(.fileWriteUnknown) }
    try png.write(to: URL(fileURLWithPath: path), options: .atomic)
}

try MainActor.assumeIsolated {
    // Use one fixed instant for the clock and both reset times. No Codex client or cache is involved.
    let now = Date(timeIntervalSince1970: 1_746_178_860) // 2 May 2025 at 09:41 UTC
    let fixture = UsageSnapshot(
        updatedAt: now,
        short: UsageWindow(usedPercent: 24, windowDurationMins: 300, resetsAt: now.timeIntervalSince1970 + 7_200),
        weekly: UsageWindow(usedPercent: 62, windowDurationMins: 10_080, resetsAt: now.timeIntervalSince1970 + 259_200),
        resets: 3, plan: .plus
    )
    let single = UsageSnapshot(
        updatedAt: now,
        weekly: UsageWindow(usedPercent: 32, windowDurationMins: 10_080, resetsAt: now.timeIntervalSince1970 + 259_200),
        resets: 3, plan: .pro
    )
    func panel(_ snapshot: UsageSnapshot, small: Bool = false, large: Bool = false) -> some View {
        UsageWidgetPanel(snapshot: snapshot, small: small, large: large, now: now)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(width: small ? 164 : 344, height: large ? 360 : 164)
            .background(UsageStyle.background)
    }

    for (sample, prefix) in [(fixture, "preview"), (single, "preview-single")] {
        try render(UsageDashboard(snapshot: sample, now: now, refresh: {}), to: "build/\(prefix)-app.png")
        try render(panel(sample, small: true), to: "build/\(prefix)-small.png")
        try render(panel(sample), to: "build/\(prefix)-medium.png")
        try render(panel(sample, large: true), to: "build/\(prefix)-large.png")
    }

    let preview = HStack(spacing: 24) {
        ForEach([false, true], id: \.self) { small in
            panel(small ? fixture : single, small: small)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .compositingGroup()
                .shadow(color: .black.opacity(0.16), radius: 16, y: 10)
                .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
        }
    }
    .padding(44)
    .background {
        Ellipse().fill(.white.opacity(0.28))
            .frame(width: 740, height: 370).rotationEffect(.degrees(-22)).offset(x: -150, y: -140)
    }
    .background {
        Ellipse().fill(.teal.opacity(0.20))
            .frame(width: 770, height: 356).rotationEffect(.degrees(-16)).offset(x: 210, y: 160)
    }
    .background(LinearGradient(colors: [Color(red: 0.75, green: 0.93, blue: 0.76),
                                        Color(red: 0.47, green: 0.84, blue: 0.82)],
                               startPoint: .topLeading, endPoint: .bottomTrailing))
    .clipped()
    try render(preview, to: "docs/images/preview.png")
    print("Rendered docs/images/preview.png and eight individual views in build/ using sample data.")
}
