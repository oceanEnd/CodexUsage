# Codex Usage

Check how much Codex usage you have left and when each limit resets, without opening a terminal.

[简体中文](README.zh-CN.md) · macOS 14+ · SwiftUI & WidgetKit · [MIT](LICENSE)

![Medium and small desktop widgets showing 76% remaining in the five-hour window and 38% in the weekly window](docs/images/preview.png)

*Sample data rendered by the real widget views. At 09:41 the five-hour window has 76% left and resets at 11:41. The weekly window resets on May 5.*

## What you see

- **Two independent windows.** The bars show the percentage **remaining** in the 5-hour and weekly windows. Reset times use your local time zone. A dash means the CLI omitted a value.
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

To keep the app outside the build directory, quit it and run `./Scripts/install.sh`. This builds, replaces the previous CodexUsage bundle in `~/Applications` and opens it. Builds are signed locally, without a developer team. Set `DEVELOPER_DIR` for a nonstandard Xcode location.

## Where the numbers come from

The [client](App/CodexClient.swift) starts `codex app-server` over standard input and output. The CLI handles authentication and may contact OpenAI. After initialization, the app asks only for rate limits, requesting that individual reset-credit details be omitted.

The [decoder](Shared/Usage.swift) selects the Codex bucket and identifies windows by duration, even if their order changes. An unsupported response or a timeout leaves the last successful dashboard reading visible with an error.

The host and widget store separate display snapshots. The sandboxed widget reads the host over TCP at `127.0.0.1:51879`. The bridge accepts no commands and carries only window values, reset times, a reset count, timestamp and format version. It has no peer authentication. Other local processes could read those numbers or occupy the port. The app does not store credentials, account IDs or raw CLI responses.

## Troubleshooting

**CLI missing**  The app checks bundled ChatGPT and Codex executables, Homebrew locations and absolute directories on `PATH`. Finder can have a different environment from your shell. To select a particular executable, quit the app and run

```sh
./Scripts/build.sh
CODEX_USAGE_CLI="$(command -v codex)" build/Build/Products/Release/CodexUsage.app/Contents/MacOS/CodexUsage
```

**Widget missing after an update**  Open the app once. If it still does not appear, run `./Scripts/repair-widget.sh` to re-register the extension, then add the widget again.

**Sync error**  Check that the CLI is signed in and your account exposes supported usage windows. A network failure, a changed response or a CLI taking longer than 30 seconds can also interrupt a refresh.

## Development

```sh
./Scripts/verify.sh    # Mock CLI, cache and loopback tests, signed Release build
./Scripts/preview.sh   # Render README images without using your account
```

The [CI workflow](.github/workflows/ci.yml) runs the offline suite on macOS. See [Contributing](CONTRIBUTING.md) for targeted and optional live checks.

Codex Usage is an independent project. It is not affiliated with or endorsed by OpenAI.
