# Codex Usage

在 Mac 菜单栏和桌面小组件查看 ChatGPT 套餐、Codex 剩余额度和重置时间。

[English](README.md) · macOS 14 及以上 · SwiftUI 与 WidgetKit · [MIT 许可](LICENSE)

![中号 Pro 小组件显示周额度剩余 68%，小号 Plus 小组件显示五小时额度剩余 76%、周额度剩余 38%](docs/images/preview.zh-CN.png)

*图中使用示例数据。左侧 Pro 圆环显示的周额度将在 5 月 5 日重置。右侧 Plus 的两项额度分别在 11 点 41 分和 5 月 5 日重置。*

## 怎样看额度

- **套餐**　支持识别 Free、Go、Plus、Pro、Team、Business、Enterprise 和 Edu。各档 Pro 统一显示为 Pro。[额度规则](https://help.openai.com/en/articles/20001625-understanding-chatgpt-and-codex-shared-usage-limits)可能因账户而异。
- **剩余额度**　只有一个周期时用圆环显示剩余百分比，有两个周期时分别显示进度条。周期按 CLI 返回的实际时长标注，例如 30 天。若缺少时长，仍显示百分比，不推测周期。重置时间按本机时区显示。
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

要安装到 `~/Applications`，先退出应用，再运行 `./Scripts/install.sh`。默认安装不会新增登录项。更新时脚本会原子替换应用，保持原路径可用。小组件注册检查失败时会尝试回滚。构建采用本机临时签名，无需开发者团队。自定义 Xcode 路径时，将 `DEVELOPER_DIR` 指向其 `Contents/Developer` 目录。

## 登录时自动恢复小组件注册（可选）

如果 macOS 更新后在「编辑小组件」里找不到 Codex Usage，可以启用登录检查。这项功能需要把应用安装到 `~/Applications`。`./Scripts/run.sh` 只会打开构建目录中的应用。

| 操作 | 在仓库根目录运行 |
| --- | --- |
| 安装并启用检查 | `./Scripts/install.sh --with-widget-login` |
| 已安装新版，单独启用检查 | `./Scripts/widget-login.sh enable` |
| 查看启用状态和上次检查结果 | `./Scripts/widget-login.sh status` |
| 停用登录检查，保留应用 | `./Scripts/widget-login.sh disable` |

启用时和每次登录 Mac 桌面时，系统都会通过当前用户的 LaunchAgent 运行检查程序。首次检查约 6 秒后，程序会复核一次。必要时再等 12 秒做最后一次检查，随后退出。检查期间不会启动主应用，也不会查询 Codex 或访问账户。

只有确认注册缺失，且应用与扩展的标识和签名通过校验时，检查程序才会尝试补回注册。它会保留手动禁用状态、调试选择和已选中的其他副本。

**手动修复**　保留桌面上现有的小组件，运行 `./Scripts/repair-widget.sh`，无需启用登录检查。脚本优先使用已安装的应用，未安装时会构建本地版本。两种修复方式都不会改动桌面布局。如果已经移除了小组件，修复后请在「编辑小组件」里重新添加。

## 数据来源与隐私

[客户端](App/CodexClient.swift)通过标准输入输出连接 [Codex App Server](https://learn.chatgpt.com/docs/app-server)。CLI 负责认证，并可能访问 OpenAI 服务。应用通过 `account/rateLimits/read` 查询额度，同时要求省略每次重置的明细。

[解析逻辑](Shared/Usage.swift)从 Codex 额度数据中读取套餐 `planType` 和周期时长 `windowDurationMins`。额度请求成功但没有返回可识别的套餐时，应用会额外调用 `account/read`，并设置 `refreshToken: false`。套餐查询失败不影响额度显示。若额度查询本身失败，面板会保留上一次成功的读数并提示错误。

主应用和小组件分别缓存快照，包含已识别的套餐名称、各周期额度、重置时间、可用重置次数、更新时间和格式版本。小组件通过 `127.0.0.1:51879` 的 TCP 回环连接读取快照。服务端不接受命令，也不验证进程身份，其他本机进程可能读取快照或占用端口。Codex Usage 不保存凭据、账户 ID、邮箱地址、点数余额或 CLI 原始响应。

## 常见问题

**找不到 CLI**　默认查找 ChatGPT 和 Codex 内置程序、Homebrew 目录以及 `PATH` 中的绝对路径。访达启动的应用可能没有继承终端环境。要手动指定 CLI，先退出应用，在终端确认 `command -v codex` 返回绝对路径，再运行以下命令。

```sh
./Scripts/build.sh
CODEX_USAGE_CLI="$(command -v codex)" build/Build/Products/Release/CodexUsage.app/Contents/MacOS/CodexUsage
```

**同步异常**　检查 CLI 登录状态和账户是否提供支持的额度窗口。网络故障、响应格式变化或超过 30 秒的查询也会中断同步。

## 开发与测试

```sh
./Scripts/verify.sh    # 模拟 CLI、缓存、回环测试、Release 构建与签名校验
./Scripts/preview.sh   # 用示例数据生成中英文配图，无需登录
```

[自动化检查](.github/workflows/ci.yml)使用离线测试。按模块测试和可选的真实查询见[贡献指南](CONTRIBUTING.md)。

本项目由社区独立开发，未获 OpenAI 官方背书。
