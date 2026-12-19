# Codex Usage

在 Mac 菜单栏和桌面查看 Codex 还剩多少额度、什么时候重置。

[English](README.md) · macOS 14 及以上 · SwiftUI 与 WidgetKit · [MIT 许可](LICENSE)

![Codex Usage 中号和小号桌面组件，五小时额度剩余 76%，每周额度剩余 38%](docs/images/preview.zh-CN.png)

*用真实小组件视图渲染的示例数据。上午 9 点 41 分，五小时额度还剩 76%，将在 11 点 41 分重置。周额度还剩 38%，将在 5 月 5 日重置。*

## 怎样看额度

- **五小时与每周额度** 各用一条进度条显示**剩余百分比**。重置时间按本机时区显示，CLI 未返回的字段显示「—」。
- **可用重置次数** 显示在右下角的星光标记旁。点击组件会打开主面板并查询最新数据，不会消耗重置次数。
- **更新状态** 会区分已同步、缓存和待更新。主应用约每分钟查询一次，Mac 唤醒时也会刷新。超过 15 分钟的数据会提示待更新。桌面组件的实际刷新时间由 WidgetKit 决定。

支持小、中、大三种尺寸。关闭窗口后菜单栏仍会继续同步，退出应用即可停止查询。

## 在 Mac 上运行

需要 macOS 14 或更高版本、完整的 Xcode、[XcodeGen](https://github.com/yonaskolb/XcodeGen)，以及支持 `account/rateLimits/read` 且已通过 ChatGPT 登录的 [Codex CLI](https://github.com/openai/codex)。离线测试无需登录。首次使用先打开 Xcode 完成初始化，再在仓库根目录运行以下命令。

```sh
brew install xcodegen
./Scripts/run.sh
```

等主应用首次同步成功，右键点按桌面，选择「编辑小组件」，搜索 **Codex Usage**。

长期使用时，先退出应用，再执行 `./Scripts/install.sh`。脚本会构建并替换 `~/Applications` 中的 CodexUsage，随后启动。采用本机临时签名，无需开发者团队。自定义 Xcode 路径时，将 `DEVELOPER_DIR` 指向其 `Contents/Developer` 目录。

## 数据来源与隐私

[客户端](App/CodexClient.swift)通过标准输入输出连接 `codex app-server`。CLI 负责认证，并可能访问 OpenAI 服务。完成初始化后，应用只查询额度，同时要求省略每次重置的明细。

[解析逻辑](Shared/Usage.swift)优先选取 Codex 的额度，按窗口持续时间识别五小时和每周额度，字段顺序交换也能识别。响应不受支持或请求超时时，面板会保留上一次成功的读数并提示错误。

主应用和小组件分别缓存显示所需的快照。沙盒内的小组件通过 `127.0.0.1:51879` 的 TCP 回环连接读取数据。服务端不接受命令，传输内容限于额度窗口、重置时间、可用次数、更新时间及格式版本。回环连接没有进程身份认证，其他本机进程可能读取这些数值或占用端口。应用不保存凭据、账户 ID 或 CLI 原始响应。

## 常见问题

**找不到 CLI**　默认查找 ChatGPT 和 Codex 内置程序、Homebrew 目录以及 `PATH` 中的绝对路径。访达启动的应用可能没有继承终端环境。要手动指定 CLI，先退出应用，在终端确认 `command -v codex` 返回绝对路径，再运行以下命令。

```sh
./Scripts/build.sh
CODEX_USAGE_CLI="$(command -v codex)" build/Build/Products/Release/CodexUsage.app/Contents/MacOS/CodexUsage
```

**系统更新后找不到小组件**　先打开一次应用。如果仍找不到，运行 `./Scripts/repair-widget.sh` 重新注册扩展，再添加小组件。

**同步异常**　检查 CLI 登录状态和账户是否提供支持的额度窗口。网络故障、响应格式变化或超过 30 秒的查询也会中断同步。

## 开发与测试

```sh
./Scripts/verify.sh    # 模拟 CLI、缓存、回环测试、Release 构建与签名校验
./Scripts/preview.sh   # 用示例数据生成中英文配图，无需登录
```

[自动化检查](.github/workflows/ci.yml)使用离线测试。按模块测试和可选的真实查询见[贡献指南](CONTRIBUTING.md)。

本项目由社区独立开发，未获 OpenAI 官方背书。
