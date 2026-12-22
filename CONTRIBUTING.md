# Contributing to Codex Usage

Use `./Scripts/verify.sh` to run the default offline suite and build the host and widget. No Codex login, real usage data or developer team is required. Edit [project.yml](project.yml) for target changes. XcodeGen recreates the project during each build.

| Change | Where to work | Focused check |
| --- | --- | --- |
| CLI protocol, date handling or cache | `App/CodexClient.swift` and `Shared/Usage.swift` | `./Scripts/test.sh` |
| Host and widget transport | `App/SnapshotServer.swift` and `Shared/Loopback.swift` | `./Scripts/test-bridge.sh` |
| Widget registration at login | `WidgetCheck/` and `Scripts/widget-login.sh` | `./Scripts/test-widget-login.sh` |
| Layout or translations | `Shared/UsageView.swift` and both language folders | `./Scripts/preview.sh` |
| Icon | `Tools/RenderIcon.swift` | `xcrun swift Tools/RenderIcon.swift` |

For login recovery changes, test missing registration, disabled widgets and failed queries separately. Only confirmed absence should trigger repair. Keep the offline suite isolated from the user’s LaunchAgents and desktop layout.

For a protocol change, reduce the example to artificial values in [MockServer.swift](Tests/Fixtures/MockServer.swift). Cover both a successful reply and the failure mode. Keep the display snapshot independent from the raw reply. Do not attach CLI logs, authentication files, account identifiers or actual usage records to an issue.

## Optional live checks

- `./Scripts/test.sh --live` makes a read-only usage query with your signed-in CLI.
- `./Scripts/test-bridge.sh --live` checks for a valid snapshot from a running, synced app.

For widget changes, check all three sizes on the desktop. Verify the update time after a refresh, then quit the host and wait for WidgetKit to request a new timeline. A previously synced widget should display the cached state.
