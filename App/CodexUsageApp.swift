import SwiftUI
import WidgetKit
import AppKit

@MainActor final class UsageModel: ObservableObject {
    @Published var snapshot = SnapshotCache.read()
    @Published var error: String?
    @Published var loading = false
    @Published var bridgeError: String?
    private let server = SnapshotServer()
    private var refreshTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?

    init() {
        server.status = { [weak self] message in
            Task { @MainActor in
                self?.bridgeError = message
                if message == nil { WidgetCenter.shared.reloadAllTimelines() }
            }
        }
        // The initial disk cache belongs to the dashboard. Only publish live reads.
        server.start()
        // App-owned lifetime: closing or hiding any window must not cancel refreshes.
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                do { try await Task.sleep(for: .seconds(60)) } catch { break }
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    deinit {
        refreshTask?.cancel()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    func refresh() async {
        guard !loading else { return }
        server.start()
        loading = true
        defer { loading = false }
        do {
            let fresh = try await Task.detached(priority: .utility) { try CodexClient.fetch() }.value
            snapshot = fresh
            server.update(fresh)
            do {
                try SnapshotCache.write(fresh)
                error = nil
            } catch {
                self.error = String(localized: "Usage updated, but the local cache could not be saved.")
            }
            // Live widget reads still work if writing the app's cache failed.
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

final class UsageAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct UsageMenu: View {
    @ObservedObject var model: UsageModel
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button(String(localized: "Open Codex Usage")) {
            openWindow(id: "usage")
            NSApplication.shared.activate()
        }
        Button {
            Task { await model.refresh() }
        } label: {
            Text(model.loading ? String(localized: "Syncing…") : String(localized: "Refresh Now"))
        }
        .disabled(model.loading)
        Text(String(localized: "Syncs every minute"))
        if let error = model.error ?? model.bridgeError { Text(error) }
        Divider()
        Button(String(localized: "Quit Codex Usage")) { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}

@main struct CodexUsageApp: App {
    @NSApplicationDelegateAdaptor(UsageAppDelegate.self) private var delegate
    @StateObject private var model = UsageModel()
    var body: some Scene {
        Window("Codex Usage", id: "usage") {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                UsageDashboard(snapshot: model.snapshot, loading: model.loading,
                               error: model.error ?? model.bridgeError, now: context.date) {
                    Task { await model.refresh() }
                }
            }
            .preferredColorScheme(.light)
            .onOpenURL { url in
                if url.scheme == "codexusage", url.host == "refresh" {
                    Task { await model.refresh() }
                }
            }
        }.windowResizability(.contentSize)
        MenuBarExtra("Codex Usage", systemImage: "terminal", isInserted: .constant(true)) {
            UsageMenu(model: model)
        }
        .menuBarExtraStyle(.menu)
    }
}
