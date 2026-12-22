# Codex Usage

See your ChatGPT plan, remaining Codex usage and reset times in the Mac menu bar and desktop widgets.

[简体中文](README.zh-CN.md) · macOS 14+ · SwiftUI & WidgetKit · [MIT](LICENSE)

![A medium Pro widget with 68% left for the week and a small Plus widget with 76% left for five hours and 38% for the week](docs/images/preview.png)

*Both widgets use sample data. The Pro ring on the left resets on May 5. The Plus bars on the right reset at 11:41 and on May 5.*

## What you see

- **Plan.** Codex Usage recognizes Free, Go, Plus, Pro, Team, Business, Enterprise and Edu. All Pro tiers appear as Pro. [Usage limits](https://help.openai.com/en/articles/20001625-understanding-chatgpt-and-codex-shared-usage-limits) can vary by account.
- **Remaining usage.** One reported window gets a ring. Two get separate bars. The labels follow the durations the CLI reports, including periods such as 30 days. If a duration is missing, the widget shows the percentage without guessing the period. Reset times use your local time zone.
- **Available resets.** The sparkles badge shows the count reported by Codex. Clicking the widget opens the dashboard and refreshes the numbers. It never spends a reset.
- **Freshness.** The menu bar app checks about once a minute and on wake. The widget labels cached data and flags live snapshots over 15 minutes old. WidgetKit controls the actual refresh schedule.

Choose a small, medium or large widget. The menu bar app keeps refreshing after you close the window. Quit it to stop background queries.

## Run it

You need macOS 14 or later, full Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen), and a [Codex CLI](https://github.com/openai/codex) signed in with ChatGPT that supports `account/rateLimits/read`. The offline tests require no account. Open Xcode once to finish setup, then run these commands from the repository root.

```sh
brew install xcodegen
./Scripts/run.sh
```

Wait for the first successful sync. Right-click the desktop, choose **Edit Widgets** and search for **Codex Usage**.

To install in `~/Applications`, quit the app and run `./Scripts/install.sh`. The default install adds no login item. Updates replace the app atomically so the path stays available. If widget registration fails, the installer attempts to roll back. Builds use ad hoc signing without a developer team. For a custom Xcode location, set `DEVELOPER_DIR` to its `Contents/Developer` directory.

## Optional widget recovery at login

If Codex Usage disappears from **Edit Widgets** after a macOS update, you can have the app’s bundled helper check the widget registration at login. This requires an installation in `~/Applications`. `./Scripts/run.sh` opens the copy in the build directory.

| Action | Run from the repository root |
| --- | --- |
| Install and enable the check | `./Scripts/install.sh --with-widget-login` |
| Enable it for an installed copy that includes the helper | `./Scripts/widget-login.sh enable` |
| View the status and last result | `./Scripts/widget-login.sh status` |
| Disable the check and keep the app | `./Scripts/widget-login.sh disable` |

A per-user LaunchAgent runs the helper when you enable it and at each desktop login. The helper checks again after about 6 seconds, waits another 12 seconds for one final retry if needed, then exits. It never opens the app, queries Codex or accesses your account.

The helper repairs a missing registration only after verifying the app and widget identifiers and signatures. It leaves disabled widgets, debugger selections and other selected copies alone.

**Manual repair**  Leave any existing widget in place and run `./Scripts/repair-widget.sh`. This works even if you skip the login check. The script uses the installed app first and builds a local copy if needed. Both repair methods preserve the desktop layout. If the widget was already removed, add it again from **Edit Widgets** after repair.

## Where the numbers come from

The [client](App/CodexClient.swift) talks to [Codex App Server](https://learn.chatgpt.com/docs/app-server) over standard input and output. The CLI handles authentication and may contact OpenAI. The app requests `account/rateLimits/read` without individual reset-credit details.

The [decoder](Shared/Usage.swift) reads `planType` and `windowDurationMins` from the Codex limits. If a valid usage response lacks a recognized plan, the app tries `account/read` with `refreshToken: false`. A failed plan lookup leaves the usage figures intact. If the usage query itself fails, the dashboard keeps the last successful reading and shows an error.

The app and widget each cache a snapshot containing the recognized plan name, usage windows, reset times, reset count, timestamp and format version. The widget reads this snapshot over TCP at `127.0.0.1:51879`. The bridge accepts no commands and has no peer authentication. Other local processes could read the snapshot or occupy the port. Codex Usage does not store credentials, account IDs, email addresses, credit balances or raw CLI responses.

## Troubleshooting

**CLI missing**  The app checks bundled ChatGPT and Codex executables, Homebrew locations and absolute directories on `PATH`. Finder can have a different environment from your shell. To select a particular executable, quit the app and run

```sh
./Scripts/build.sh
CODEX_USAGE_CLI="$(command -v codex)" build/Build/Products/Release/CodexUsage.app/Contents/MacOS/CodexUsage
```

**Sync error**  Check that the CLI is signed in and your account exposes supported usage windows. A network failure, a changed response or a CLI taking longer than 30 seconds can also interrupt a refresh.

## Development

```sh
./Scripts/verify.sh    # Mock CLI, cache and loopback tests, signed Release build
./Scripts/preview.sh   # Render README images without using your account
```

The [CI workflow](.github/workflows/ci.yml) runs the offline suite on macOS. See [Contributing](CONTRIBUTING.md) for targeted and optional live checks.

Codex Usage is an independent project. It is not affiliated with or endorsed by OpenAI.
