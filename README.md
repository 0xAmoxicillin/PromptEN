<div align="center">

<img src="Assets/AppIcon-256.png" width="128" alt="PromptEN App Icon" />

# PromptEN

**中文思考 · 英文表达 —— 为 AI Coding Agent 打造的原生 macOS 悬浮互译器（自动识别 20+ 语言）**

[![Platform](https://img.shields.io/badge/platform-macOS%2013%2B-000000?logo=apple&logoColor=white)](#快速开始)
[![Swift](https://img.shields.io/badge/Swift-5-F05138?logo=swift&logoColor=white)](#项目结构)
[![License](https://img.shields.io/badge/license-MIT-22c55e)](LICENSE)
[![Release](https://img.shields.io/badge/release-v1.0.0-6366f1)](https://github.com/0xAmoxicillin/PromptEN/releases/latest)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-ff69b4)](#贡献)

超轻量 · 零第三方依赖 · 开源免费 —— 常驻屏幕边缘的「黑曜石灵动胶囊」。
`⌘⇧R` 一键把剪贴板里的中文 prompt 变成地道美式工程师英文，也能把 Agent 的英文回复译回中文；**自动识别并互译 20+ 种语言**（中 / 英 / 日 / 韩 / 俄 / 法 / 德 / 西 / 越 / 阿…）。

<img src="docs/promo.gif" width="720" alt="PromptEN real product demo" />

<sub>🎬 真实录屏（Openscreen 一镜到底 · 自动跟随放大）：点开灵动岛用中文写需求 → 回车秒出地道英文 Prompt → 一键「切回粘贴」发给 Claude Code → 日语 / 韩语等 20+ 语种同样一键转英文 · <a href="docs/promo.mp4">高清 MP4</a></sub>

</div>

---

## 为什么是 PromptEN？

| 痛点 | PromptEN 的答案 |
| --- | --- |
| **用模型最擅长的语言下指令**：英文原生表达更贴合海外模型 / Coding Agent 的训练语料与指令分布，「中文思考，英文表达」更稳、更少歧义 | 中 → 英自动识别，输出地道的美式硅谷工程师英文，而不是逐字直译 |
| **中文直译 ≠ 好 prompt**：接口/入参/越权这类词直译成 interface / abnormal / unauthorized 会让 Agent 理解跑偏 | 内置面向 AI Coding Agent 的术语与风格规则：endpoint、IDOR、authorization bypass、unexpected response… 可选 Claude Code / Codex / Gemini 风格，支持「直译」与「结构化增强 / 提炼」 |
| **别再来回复制到聊天框**：跟海外同事、跨境沟通、看 Agent 的英文回复，以前要复制到 DeepSeek / 豆包翻译再复制回来 | 悬浮胶囊 + `⌘⇧R` 零弹窗秒译剪贴板：选中 → `⌘X` → `⌘⇧R` → 胶囊变绿 → `⌘V`，光标不离开原窗口 |
| **模型后端自由选** | 若本机已配置 **Magpie** 局域网网关，PromptEN 自动发现并跟随（推荐搭配你网关里已有的免费 / 快速模型）；也支持任意 OpenAI 兼容中转站、Gemini、Claude。模型与费用取决于你自己配置的接口；PromptEN 负责用停笔预推理 + 双路竞速 + 缓存让任何模型都更快更稳 |

## 核心特性

- **黑曜石灵动胶囊，三级形态**
  - **迷你胶囊 `218 × 38` px**：静贴屏幕边缘，零弹窗、不抢焦点；待机时有像素小螃蟹 Clawd 在胶囊顶上散步
  - **Spotlight 输入条 `392 × 136` px**：`⌘⇧E` 展开，原生 NSTextView，完美兼容 macOS 中文输入法
  - **结果抽屉**：译文流式出现时自动向下展开；`切回粘贴 ↵` 一键复制 + 缩回胶囊 + 切回刚才的窗口
- **智能双向互译 + 20+ 语言**：自动识别任意语言；`智能互译`（中→英 / 任意外语→中）；日/韩/俄/法/德/西/葡/越/阿/泰/意/土/印尼/荷/波/乌/印地… 以及任意自定义语种；一键回译
- **AI Agent 专用 Prompt 引擎**：面向 Claude Code / OpenAI Codex / Google Gemini 的术语校准与风格规则；`直译` / `结构化增强` / `要点提炼` 三种模式
- **`CodeLiteralShield` 代码块保护**：翻译前把 ≥60 字符的多行 ` ``` ` 代码块替换为 `[[CODE_BLOCK_n]]` 占位符，译后原样回填——代码块 100% 零改动，行内代码 / 路径 / URL 由提示词约束保留
- **通用模型加速引擎（任何模型都快且准）**：停笔 `0.75s` 静默预推理 · TLS/TCP 连接预热 · `2.6s` 慢节点双路竞速（主请求已出字或限流时自动放弃兜底，绝不空等）· `429/503` 自动退避重试 · 模型能力记忆（Qwen3 `enable_thinking: false` / Gemini `thinkingBudget: 0` / `reasoning_effort: low`，不支持则毫秒级无感降级）· 80 条内存缓存
- **多后端**：Magpie 局域网自动跟随（读取 `~/.config/magpie/gateway.json` 与物理网卡 IP，离线回退 `127.0.0.1`；模型与额度由你的 Magpie 配置决定）· OpenAI 兼容中转 · Gemini · Claude
- **4 套皮肤**：黑曜石 / 熔金 / 极光 / 霓虹，设置页实时切换
- **原生轻量**：纯 Swift + AppKit/SwiftUI，无任何第三方依赖，单条 `swiftc` 命令编译；`LSUIElement` 无 Dock 图标，常驻菜单栏
- **安全**：API Key 存 macOS 登录钥匙串（Keychain），旧版 UserDefaults 明文自动迁移；Gemini Key 只走 `x-goog-api-key` 请求头，不进 URL；翻译历史仅本地保存最近 15 条

## 界面截图

| 迷你胶囊 | 展开输入条 |
| --- | --- |
| <img src="docs/screenshots/capsule.png" width="360" alt="mini capsule" /> | <img src="docs/screenshots/input.png" width="420" alt="input bar" /> |
| **真实翻译结果（中 → 英）** | **设置页 · 换肤** |
| <img src="docs/screenshots/result.png" width="420" alt="translation result" /> | <img src="docs/screenshots/settings.png" width="420" alt="settings & skins" /> |

**操作演示 GIF（原始录屏）**

<img src="docs/demo.gif" width="560" alt="PromptEN operation demo" />

<div align="center">
<img src="docs/logo-anim.gif" width="220" alt="PromptEN logo animation" />

<sub>Logo 展示图：[Assets/LogoShowcase.png](Assets/LogoShowcase.png) · Logo 动画：[docs/logo-anim.gif](docs/logo-anim.gif) · 宣传短片：[docs/promo.mp4](docs/promo.mp4) · Logo 开场片：[docs/logo-intro.mp4](docs/logo-intro.mp4)</sub>
</div>

## 实测速度

> 测试环境：Apple M3 · macOS 26.7.3 · 经本机 Magpie 网关调用的 `auto/hy4flash-free` 模型（模型与额度由 Magpie 配置决定）· 2026-12-15 实测。实际耗时受模型负载与网络影响，仅供参考。

| 场景 | 首 token | 完整译文 | 备注 |
| --- | --- | --- | --- |
| 中 → 英短指令 | 1.8 – 3.5 s | 4.3 – 5.0 s | 例：`帮我把这个接口改成异步的，并补上错误处理和单元测试。` |
| 中 → 英含代码块 | 2.8 s | 3.7 s | `CodeLiteralShield` 生效，代码块原样保留 |
| 英 → 中 | 1.5 – 1.7 s | 2.8 – 3.5 s | 例：Agent 的英文回复 / 报错信息 |
| 结构化增强（中 → 英） | 1.7 s | 2.8 s | `增强` 模式 |
| 缓存命中 | ~1 ms | ~1 ms | 80 条内存缓存 |
| 冷启动首次请求 | 7.2 s | 10.8 s | 模型冷加载，仅首次 |

## 与同类工具对比

| | **PromptEN** | Parlance | Easydict / Bob / Pot | 沉浸式翻译 | 手动复制到聊天框 |
| --- | --- | --- | --- | --- | --- |
| 形态 | 悬浮灵动岛胶囊 + 菜单栏，不抢焦点 | 浮动面板 | 菜单栏 / 划词词典 | 浏览器扩展 | — |
| 开源免费 | ✅ MIT 全功能开源 | CLI 开源，Mac App 付费 | 部分开源 | 部分免费 | — |
| AI Agent Prompt 优化 | ✅ 术语 / 风格 / 结构化，Claude Code·Codex·Gemini | ✅ 改写与解释 | ❌ 通用翻译 | ❌ | ❌ |
| 中 ⇄ 英双向 | ✅ | ✅ | ✅ | ✅ | ✅ |
| 本地 / 局域网模型 | ✅ Magpie 自动发现 + 任意 OpenAI 兼容 | BYOK 云端 / Ollama | 多引擎 | 多引擎 | — |
| 零弹窗剪贴板秒译 | ✅ `⌘⇧R` | ❌ | 部分 | ❌ | ❌ |
| 代码块保护 | ✅ 占位符回填 | ✅ 占位符 | ❌ | ❌ | — |
| 换肤 | ✅ 4 套 | — | — | — | — |

> 对比基于各产品公开资料（2026-12），仅作参考。我们在公开渠道没有找到「悬浮胶囊 + AI Coding Agent 专用 prompt 优化 + 本地模型自动跟随 + 全功能开源」完全同款的项目——如果你知道，欢迎提 Issue 告诉我们。

## 快速开始

### 下载安装（macOS 13+，Apple Silicon）

1. 前往 [Releases](https://github.com/0xAmoxicillin/PromptEN/releases/latest) 下载 `PromptEN-v1.0.0-macOS-arm64.zip`
2. 解压后把 `PromptEN.app` 拖进「应用程序」
3. 首次打开若被 Gatekeeper 拦截（ad-hoc 签名、未公证）：右键 → 打开；或执行：

   ```bash
   xattr -dr com.apple.quarantine /Applications/PromptEN.app
   ```

4. 启动后屏幕右上角出现胶囊，菜单栏出现双气泡图标

### 从源码构建

```zsh
./build.sh        # 编译 + 拷贝图标 + ad-hoc 签名，产物 PromptEN.app
open PromptEN.app
```

依赖：macOS 13+、Xcode Command Line Tools（`swiftc`）。`build.sh` 会自动生成 Info.plist、拷贝 `Assets/AppIcon.icns`、编译全部 `Sources/*.swift` 并签名；Intel Mac 上执行同一命令即可原生编译。

## 使用方法

| 操作 | 快捷键 |
| --- | --- |
| 展开 / 收起输入条 | `⌘⇧E`（设置页可换 `⌃⌥E` / `⌥Z` / `⌥\`` / `⌘⇧L`） |
| 无弹窗秒译剪贴板 | `⌘⇧R` |
| 翻译 | `Enter`（`Shift+Enter` 换行） |
| 清空 / 收起 | `Esc` |
| 彻底隐藏到菜单栏 | `⌘W` |
| 退出 | `⌘Q` |

**最丝滑的用法（零弹窗盲翻）**：在终端 / IDE 里选中中文 prompt → `⌘X` 剪切 → `⌘⇧R` → 胶囊变绿 `✓ 已复制英语` → `⌘V` 粘贴。全程光标不离开原窗口。

**展开模式**：`⌘⇧E` 打开输入条，直接输入或粘贴（粘贴自动翻译）→ 译文流式出现在结果抽屉 → `切回粘贴 ↵` 自动复制并切回上一个 App。

## 配置

- **Magpie 跟随（默认）**：自动读取 `~/.config/magpie/gateway.json` 的端口与 `caller-keys.json` 密钥，跟随本机局域网 IP；离线自动回退 `127.0.0.1` 并绕过系统代理直连。模型默认 `auto/hy4flash-free`，会从网关 `/v1/models` 自动发现可用免费 / 快速模型。
- **自定义中转 / OpenAI 兼容 · Gemini · Claude**：设置页填入 Base URL、API Key、Model；支持常见模型快捷 chips 与「测试连接」。
- **换肤**：设置页「皮肤」——黑曜石 / 熔金 / 极光 / 霓虹。
- **其它开关**：静默预推理、双路竞速、粘贴自动翻译、失焦自动隐藏、像素小螃蟹显示等。

## 隐私与安全

- 无遥测、无自建服务器：翻译请求只会发往你在设置里配置的接口
- API Key 保存在 macOS 登录钥匙串（Keychain），旧版 UserDefaults 明文 Key 会在首次启动时自动迁移并清除
- Gemini Key 仅通过 `x-goog-api-key` 请求头传递，不进入 URL
- 翻译历史仅保存在本地 UserDefaults（最多 15 条）

## 项目结构

```
PromptEN/
├── Sources/                        # Swift 源码（9 个文件，约 5,000 行，零第三方依赖）
│   ├── AppMain.swift               # 悬浮 NSPanel、菜单栏、全局快捷键、多屏定位
│   ├── Views.swift                 # SwiftUI 界面、4 套皮肤、IME 安全输入
│   ├── DynamicIslandMascotView.swift # 灵动岛容器 + 像素小螃蟹 Clawd
│   ├── TranslatorViewModel.swift   # 状态机、停笔预推理、历史、剪贴板
│   ├── APIClient.swift             # OpenAI / Gemini / Claude 流式、双路竞速、限流重试
│   ├── Models.swift                # 语言检测、Prompt 规则、CodeLiteralShield、Keychain
│   ├── MagpieDiscovery.swift       # 局域网 Magpie 自动发现
│   ├── HotkeyManager.swift         # Carbon 全局热键
│   └── BrandLogo.swift             # 双气泡 Logo / 菜单栏模板图标
├── Assets/                         # 图标生成器（CoreGraphics）与产物
│   ├── make_app_icon.swift         # swift Assets/make_app_icon.swift Assets 一键重生成
│   ├── AppIcon.icns / AppIcon-*.png
│   └── LogoShowcase.png
├── docs/                           # 截图、demo GIF、logo 动画、宣传短片
├── build.sh                        # 一键编译 + 签名
├── LICENSE                         # MIT
└── README.md
```

**技术栈**：Swift 5 · AppKit · SwiftUI · CoreGraphics · CoreText · Carbon 全局热键 · Security（Keychain）· URLSession 流式 SSE。无第三方库、无包管理器。

## 已知限制 / Roadmap

- 目前仅支持 macOS 13+（Apple Silicon 已打包；Intel 可源码构建）
- 未做 Apple 公证（ad-hoc 签名），首次打开需右键 → 打开
- 开机自启、自定义任意快捷键、Windows 版、更多皮肤 —— 欢迎 PR / Issue

## 贡献

欢迎 Issue、PR、Star ⭐！提交 PR 前请确认 `./build.sh` 能通过编译。设计素材（`Assets/make_app_icon.swift`）与截图均可重新生成。

## License

[MIT](LICENSE) © PromptEN Contributors

---

## English

**PromptEN** is a tiny native macOS floating translator built for AI coding agents (Claude Code, OpenAI Codex, Google Gemini). *Think in Chinese, prompt in English.*

- `⌘⇧R` — silently translate your clipboard: Chinese → idiomatic US Silicon Valley engineering English, or English / Japanese / Korean / Russian / French … → Chinese. 20+ languages are auto-detected. Your cursor never leaves the terminal / IDE.
- `⌘⇧E` — open the Spotlight-style input bar with streaming results; `直译` / structured-enhancement modes; agent-specific prompt rules; `CodeLiteralShield` keeps multi-line code blocks untouched.
- Works with a local Magpie gateway (auto-discovered on your LAN) or any OpenAI-compatible relay, Gemini, or Claude endpoint. API keys live in the macOS Keychain.
- 4 skins, zero third-party dependencies, single `swiftc` build, MIT licensed.

```zsh
./build.sh && open PromptEN.app
```
