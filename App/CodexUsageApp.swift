import SwiftUI
import WidgetKit
import Combine

@MainActor final class UsageModel: NSObject, NSApplicationDelegate, ObservableObject {
    @Published private(set) var snapshot = SnapshotCache.read() // Only live reads reach the widget bridge.
    @Published private(set) var loading = false
    @Published private var syncError: String?
    @Published private var bridgeError: String?
    var error: String? { syncError ?? bridgeError }

    private let server = SnapshotServer()
    private var wakeObserver: AnyCancellable?
    private var refreshTask: Task<Void, Never>?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        server.status = { [weak self] message in
            Task { @MainActor in
                self?.bridgeError = message
                if message == nil { WidgetCenter.shared.reloadAllTimelines() }
            }
        }
        // Keep polling while the window is closed. Wait a full minute after each query.
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.syncUsage()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
    }

    deinit { refreshTask?.cancel() }

    func refresh() { Task { await syncUsage() } }

    private func syncUsage() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        server.start()
        do {
            let fresh = try await Task.detached(priority: .utility) { try CodexClient.fetch() }.value
            snapshot = fresh
            server.update(fresh)
            // A cache failure must not invalidate the live reading.
            syncError = (try? SnapshotCache.write(fresh)) == nil
                ? String(localized: "Usage updated, but the local cache could not be saved.") : nil
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            syncError = error.localizedDescription
        }
    }
}

@main struct CodexUsageApp: App {
    @NSApplicationDelegateAdaptor(UsageModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Codex Usage", id: "usage") {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                UsageDashboard(snapshot: model.snapshot, loading: model.loading, error: model.error,
                               now: context.date, refresh: model.refresh)
            }
            .preferredColorScheme(.light)
            .onOpenURL { url in
                if url.scheme == "codexusage", url.host == "refresh" { model.refresh() }
            }
        }.windowResizability(.contentSize)
        MenuBarExtra("Codex Usage", systemImage: "terminal", isInserted: .constant(true)) {
            Button("Open Codex Usage") {
                openWindow(id: "usage")
                NSApp.activate()
            }
            Button(model.loading ? "Syncing…" : "Refresh Now", action: model.refresh)
                .disabled(model.loading)
            if let plan = model.snapshot?.plan { Text("Plan: \(plan.displayName)") }
            Text("Syncs every minute")
            if let error = model.error { Text(error) }
            Divider()
            Button("Quit Codex Usage") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }.menuBarExtraStyle(.menu)
    }
}
