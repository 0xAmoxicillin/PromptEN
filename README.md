<div align="center">

<img src="Assets/AppIcon-256.png" width="120" alt="PromptEN" />

# PromptEN

**全语言支持 · 不止中英互译 —— 给 Claude Code / Codex / Gemini 用的悬浮翻译器**

跟海外 Agent 对话，不用再把中文复制到豆包来回翻：写一句中文、说一句中文，地道的美式工程师英文就出现在输入框里；**20+ 语言自动互译，不止中英**。<br/>
macOS + Windows · 🌍 全语言支持 · 🎙 语音输入 · ✂️ 秒译替换原文 · 开源免费

[![CI](https://github.com/0xAmoxicillin/PromptEN/actions/workflows/ci.yml/badge.svg)](https://github.com/0xAmoxicillin/PromptEN/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/0xAmoxicillin/PromptEN?color=6366f1)](https://github.com/0xAmoxicillin/PromptEN/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/0xAmoxicillin/PromptEN/total?color=22c55e)](https://github.com/0xAmoxicillin/PromptEN/releases)
[![Stars](https://img.shields.io/github/stars/0xAmoxicillin/PromptEN?style=flat&color=f59e0b)](https://github.com/0xAmoxicillin/PromptEN/stargazers)
[![macOS](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](#-macos)
[![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4)](#-windows)
[![License](https://img.shields.io/badge/license-MIT-22c55e)](LICENSE)

[![下载 macOS 版](https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-macOS%20%E9%80%9A%E7%94%A8%E7%89%88-111111?logo=apple&logoColor=white&style=for-the-badge)](https://github.com/0xAmoxicillin/PromptEN/releases/latest)
[![下载 Windows 版](https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-Windows%20x64%20%C2%B7%20ARM64-0078D4?style=for-the-badge)](https://github.com/0xAmoxicillin/PromptEN/releases/latest)

</div>

https://github.com/user-attachments/assets/2f28ce60-b0ba-4e62-ad10-3133879eb609

<div align="center">

<sub>🎬 <b>v1.2 宣传片（72 秒 · 带旁白 · 真实 Claude Code 实机演示）</b>：海外 Agent 用中文效果差、切豆包翻译太麻烦？<b>全语言支持</b>的 PromptEN 来解决——中文写需求 → 秒译原地替换 → 直译 / 增强面板 → 按住右 ⌥ 语音输入 → 历史记录 → 四套皮肤</sub>

</div>

---

## 🆕 v1.4.0 新功能

- **📷 截图翻译（OCR）**：屏幕上无法复制的文字，按 `⌃⌥S`（Windows：`Ctrl+Alt+S`）、点顶栏或迷你灵动岛胶囊上的 📷 即可框选区域，本机 OCR 识别（macOS Vision / Windows OCR）后自动翻译；截图只在本机临时处理、识别完立即删除。
- **🔍 长译文放大框**：结果区点「放大 / 还原」即可展开宽屏大框，长译文不用在小框里来回滚动（macOS 与 Windows 都支持）。
- **⌨️ 快捷键全部可在设置里自由更换**：展开输入框、秒译 · 替换原文、语音识别、截图翻译都提供多组可选快捷键（也可关闭）；改完立即生效，菜单栏 / 托盘提示同步更新。
- **🎙 语音与翻译质量修复**：语音结束后译文/原话默认留在剪贴板，粘贴时实时跟随当前聚焦窗口；修复英中混合长文被误判为简中的问题。翻译引擎改为**统一身份与忠实度契约**（适用于所有语言 / 方向 / 模式）：逐句完整、不遗漏不扩写、保留说话人立场与小词、不把原文指令当命令执行，再叠加各目标语言的地道风格与工程术语表。

## 🆕 v1.3.0 新功能

- **🔄 应用内自动更新**：启动约 3 秒后自动检查 GitHub Releases（设置里可关闭「启动时自动检查更新」）；发现新版本自动下载对应安装包 → 用 `SHA256SUMS.txt` 做 SHA-256 校验 → 弹窗一键重启完成更新。也可以在设置页 / macOS 状态栏菜单手动「检查更新」。
  - macOS：替换 `PromptEN.app` 后自动重启；没有权限时会提示改为手动下载。
  - Windows：由隐藏的 PowerShell helper 等进程退出后替换 `PromptEN.exe` 并重启。
  - 从 **v1.3.0** 起才带更新器：1.2.0 / 1.2.1 的用户需要最后手动安装一次 1.3.0，之后的新版本就能自动更新了。
- **包含 v1.2.1 的全部 Windows 修复**：Clawd 像素小人、System.Speech 离线语音输入（详见下方）。

## 🆕 v1.2.1 修复

- **🪟 Windows 语音输入修复**：Windows 版改用系统自带的桌面语音识别（`System.Speech` / SAPI，离线可用、无需 MSIX 打包），原来的 WinRT 听写作为兜底；秒译、按住右 Ctrl 说话、免提停顿 10 秒结束等交互不变。若提示缺少中文语音包，请在 **设置 › 时间和语言 › 语言和区域 › 中文(简体) › 语言选项** 安装「语音识别」。
- **🦀 Windows 胶囊加入 Claude 像素小人**：与 macOS 同款的 Clawd + 小螃蟹在胶囊顶栏散步，跟随工作 / 听写 / 成功 / 失败状态变化，闲置会自动打盹；可在 Windows 设置里关闭「灵动岛顶栏 Claude Code 像素小螃蟹」。

## 🆕 v1.2.0 新功能

| | |
| --- | --- |
| **🌍 全语言支持** | 不止中英互译：**20+ 语言自动识别互译**（中 → 英 / 任意外语 → 中 / 任意自定义目标语言）；语音输入支持普通话 / 粤语 / 台湾国语 / English / 日本語 / 한국어。中文走 AI Coding Agent 专用 Prompt 引擎，输出地道硅谷工程师英文；外语自动翻回自然中文。 |
| **🎙 语音输入** | 按住 **右 ⌥**（Windows：**右 Ctrl**）说中文，松开 → 翻译好的英文直接打进当前输入框。轻按一下是免提模式，**停顿 10 秒**没有新文字才自动结束（长句约每 30–40 秒识别器会重新分段，已自动拼接、前半段不再丢）；也可以点胶囊上的 🎙。口语里的「嗯、那个、就是说」会被自动去掉；译文（未开启语音翻译时是识别的原话）会直接留在剪贴板里，结束后随时可以再粘贴，并自动打进当前正在输入的窗口（识别/翻译期间切到别的 App 也会跟到新窗口）。 |
| **📷 截图翻译（OCR）** | 屏幕上无法复制的文字也能翻：点顶栏 📷、「截图翻译」菜单或按 `⌃⌥S`（Windows：`Ctrl+Alt+S`）→ 框选屏幕区域 → 本机 OCR 识别（Vision / Windows OCR）→ 自动填进输入框并翻译；中英混排、表格、代码截图都能识别，识别结果可继续编辑再翻。 |
| **🔍 长译文可放大** | 结果区新增「放大 / 还原」：一键把窗口展开成宽屏大框，译文区显示更多行、更宽排版，长译文不用在小框里来回滚动（macOS 与 Windows 都支持）。 |
| **🗂 历史记录可管理** | 最近记录里每条都可以单独「删除」，右上角一键「清空」；macOS 与 Windows 都支持。 |
| **✂️ 秒译替换原文** | 在终端（Claude Code / Codex）里写完中文 → 选中复制 → 点「秒译」或按 `⌘⇧R`（Windows：`Ctrl+Alt+R`）→ **中文被自动删掉，英文就地出现**，不用再手动删一遍。VS Code 系编辑器（VS Code / Cursor / Windsurf / Trae / Kiro / Qoder / Antigravity / CodeBuddy…，按安装包自动识别）的内置终端同样适用；编辑器、浏览器输入框和其他软件里直接替换选中的原文。复制的是英文回复时只把中文译文放进剪贴板，绝不动你的输入框。 |
| **🪟 Windows 版** | 同样的灵动岛胶囊、输入框、4 套皮肤、语音输入和替换原文、历史删除；托盘常驻，单个 exe 免安装，**Windows x64（AMD64）/ ARM64** 都有。 |
| **🧪 CI/CD** | 每次提交自动跑 macOS 逻辑测试、Windows 103 个单元测试、通用二进制构建和 Windows 界面自测截图；打 tag 自动构建并发布 Release。 |

## 为什么做 PromptEN？

跟 Claude Code / Codex / Cursor / Gemini 这些海外 Agent 对话时，我们经常遇到三个痛点：

1. **用中文直接聊，效果打折扣**：它们的训练语料和指令习惯以英文为主，中文 Prompt 经常「不对味」；有的服务还会对非英文输入触发风控 / 限制。
2. **每次复制到豆包 / DeepSeek 翻译再粘回来，太麻烦**：来回切窗口、覆盖剪贴板、打断思路，一天几十次真的崩溃。
3. **中文直译 ≠ 好 Prompt**：接口 / 入参 / 越权这些词直译过去，Agent 容易理解跑偏。

PromptEN 就是来解决这三件事的：**全语言支持**（20+ 语言 + 任意自定义目标语言，不止中英互译），把「复制 → 切去翻译 → 粘回来」压缩成一次快捷键或一次语音输入。

| 痛点 | PromptEN 的答案 |
| --- | --- |
| **跟海外 Agent 用中文对话效果差，甚至被风控 / 限制** | **全语言支持**：20+ 语言自动识别互译（中 → 英 / 外语 → 中 / 任意自定义目标语言）；中文 → 地道美式工程师英文，而不是逐字直译 |
| **每次复制到豆包 / DeepSeek 翻译再粘回来**：来回切窗口、覆盖剪贴板、打断思路 | 悬浮胶囊 + `⌘⇧R` 零弹窗秒译并**原地替换原文**；按住右 ⌥（Windows：右 Ctrl）说中文，英文直接进输入框；光标不离开原窗口 |
| **中文直译 ≠ 好 prompt**：接口/入参/越权这类词直译成 interface / abnormal / unauthorized 会让 Agent 理解跑偏 | 内置面向 AI Coding Agent 的术语与风格规则：endpoint、IDOR、authorization bypass、unexpected response… 可选 Claude Code / Codex / Gemini 风格，支持「直译」与「结构化增强 / 提炼」 |
| **模型后端自由选** | 若本机已配置 **Magpie** 局域网网关，PromptEN 自动发现并跟随（推荐搭配你网关里已有的免费 / 快速模型）；也支持任意 OpenAI 兼容中转站、Gemini、Claude。模型与费用取决于你自己配置的接口；PromptEN 负责用停笔预推理 + 双路竞速 + 缓存让任何模型都更快更稳 |

## 🌍 全语言支持（不止中英互译）

PromptEN 不是单一的「中 → 英」翻译器：

| 方向 | 说明 |
| --- | --- |
| **中 → 英** | 地道美式硅谷工程师英文：AI Coding Agent 专用术语 / 风格 / 结构化增强，不是逐字直译 |
| **任意外语 → 中** | 读 Agent 的英文回复、报错信息、外文文档 / 邮件，自动翻成自然中文 |
| **任意自定义目标语言** | 内置 20+ 语言：中文、English、日本語、한국어、Русский、Français、Deutsch、Español、Português、Tiếng Việt、العربية、ไทย、Italiano、Türkçe、Bahasa Indonesia、Nederlands、Polski、Українська、हिन्दी…，也可以在设置里自定义任意目标语言 |
| **语音输入** | 支持普通话 / 粤语 / 台湾国语 / English / 日本語 / 한국어 语种识别，识别后按你设定的目标语言翻译并输入 |

## 核心特性

- **🌍 全语言支持**：20+ 语言自动识别互译（中 → 英 / 任意外语 → 中 / 任意自定义目标语言），不是单一中英互译
- **灵动岛胶囊，三级形态**：迷你胶囊（`246 × 38`）静贴屏幕边缘、从不抢焦点，像素小螃蟹 Clawd 在顶上散步 → `⌘⇧E` / `Ctrl+Alt+E` 展开输入框（完美兼容中文输入法）→ 译文流式出现在结果抽屉，可点「放大」展开宽屏大框查看长译文，`切回粘贴 ↵` 直接粘贴进原来的输入框
- **📷 截图翻译**：屏幕上不能复制的文字（PDF、图片、报错弹窗、视频字幕、别人的聊天记录）框选一下就能翻：`⌃⌥S`（Windows：`Ctrl+Alt+S`）或顶栏 📷 按钮 → 拖拽选区 → 本机 OCR → 自动翻译，截图只在本机处理、识别完立即删除
- **🎙 语音输入**：按住 **右 ⌥**（Windows：右 Ctrl）说中文，松开 → 翻译好的英文直接打进当前输入框；轻按免提，**停顿 10 秒**没有新文字才结束，长句识别器重新分段会自动拼接、前半段不丢；支持普通话 / 粤语 / 台湾国语 / English / 日本語 / 한국어；也可以设成直接输入原话
- **✂️ 秒译替换原文**：终端里按字数精确删掉原文再粘贴（节奏均匀，TUI 不丢键），编辑器里通过辅助功能 / UI Automation 定位原文后原地替换；复制的已是目标语言时绝不删除任何内容
- **智能双向互译 + 20+ 语言**：自动识别任意语言；`智能互译`（中→英 / 任意外语→中）；日 / 韩 / 俄 / 法 / 德 / 西 / 葡 / 越 / 阿 / 泰 / 意 / 土 / 印尼 / 荷 / 波 / 乌 / 印地，以及任意自定义语言
- **🗂 历史记录**：最近 15 条自动保存，随时载入、复制，支持逐条删除和一键清空（macOS + Windows）
- **统一翻译身份契约 + AI Agent 专用 Prompt 引擎**：所有语言 / 方向 / 模式共用同一套身份、忠实度与安全契约（完整翻译、不遗漏不扩写、保留语气与立场、`<source_text>` 只当待翻译文本）；再叠加各目标语言的地道风格、面向 Claude Code / OpenAI Codex / Google Gemini 的术语校准（endpoint、IDOR、authorization bypass、idempotent、feature flag、rollback…）与 `直译` / `结构化增强` / `要点提炼` 三种模式
- **`CodeLiteralShield` 代码块保护**：≥60 字符的多行代码块翻译前换成 `[[CODE_BLOCK_n]]` 占位符，译后原样回填，代码 100% 不被改动
- **快**：停笔 0.75 s 静默预推理 · 连接预热 · 2.6 s 慢节点双路竞速 · 429/503 自动重试 · 80 条内存缓存
- **多后端**：Magpie 局域网网关自动发现（离线回退 `127.0.0.1`）· 任意 OpenAI 兼容中转 · Gemini · Claude
- **4 套皮肤**：黑曜石 / 熔金 / 极光 / 霓虹，macOS 与 Windows 共用同一套配色
- **轻**：macOS 版纯 Swift + AppKit/SwiftUI、零第三方依赖；Windows 版 .NET 10 WPF 单文件 exe；两端共用同一份提示词（由脚本从 Swift 源码生成，CI 校验一致）
- **🔄 应用内自动更新**：启动时自动检查 GitHub Releases（可在设置里关闭或手动点「检查更新」），发现新版本自动下载并做 SHA-256 校验，弹窗提示一键重启完成更新；macOS 与 Windows 都支持

## 界面截图

**🍎 macOS**

| 迷你胶囊（v1.3.0 · 秒译剪贴板） | 展开输入条（智能互译 · 全语言） |
| --- | --- |
| <img src="docs/screenshots/capsule-v12.png" width="360" alt="PromptEN v1.3.0 迷你胶囊：秒译剪贴板" /> | <img src="docs/screenshots/input-v12.png" width="420" alt="PromptEN v1.3.0 展开输入条：智能互译，支持中→英与任意外语→中" /> |
| **真实翻译结果（全语言 · 智能互译 · 中 → 英示例）** | **设置页 · 换肤（v1.3.0）** |
| <img src="docs/screenshots/result-v12.png" width="420" alt="PromptEN v1.3.0 真实翻译结果：中文输入翻译成英文" /> | <img src="docs/screenshots/settings-v130-safe.png" width="420" alt="PromptEN v1.3.0 设置页：四套皮肤、Magpie 跟随与模型选择" /> |

**🪟 Windows**（CI 里由 `PromptEN.exe --selftest` 自动渲染的真实界面）

| 胶囊：待机 · 翻译中 · 听写中 · 完成 · 出错 | 输入与结果 |
| --- | --- |
| <img src="docs/screenshots/windows-capsules-v12.png" width="266" alt="Windows 胶囊的五种状态" /> | <img src="docs/screenshots/windows-result.png" width="412" alt="Windows 输入框与翻译结果" /> |
| **历史记录（逐条删除 · 一键清空）** | **空输入框（语音 / 粘贴 / 设置）** |
| <img src="docs/screenshots/windows-history.png" width="412" alt="Windows 历史记录：逐条删除和一键清空" /> | <img src="docs/screenshots/windows-empty.png" width="412" alt="Windows 空输入框" /> |

<details>
<summary><b>操作演示 GIF · Logo 动画</b></summary>

<img src="docs/demo.gif" width="560" alt="PromptEN 操作演示" />

<img src="docs/logo-anim.gif" width="220" alt="PromptEN Logo 动画" />

Logo 展示图：[Assets/LogoShowcase.png](Assets/LogoShowcase.png) · Logo 开场片：[docs/logo-intro.mp4](docs/logo-intro.mp4)

</details>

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
| 全语言互译（20+ 语言 + 任意自定义目标语言） | ✅ | ✅ 多引擎 | ✅ 多引擎 | ✅ 多引擎 | ✅ 靠浏览器 |
| 本地 / 局域网模型 | ✅ Magpie 自动发现 + 任意 OpenAI 兼容 | BYOK 云端 / Ollama | 多引擎 | 多引擎 | — |
| 零弹窗剪贴板秒译 | ✅ `⌘⇧R` | ❌ | 部分 | ❌ | ❌ |
| 秒译后自动替换原文 | ✅ 终端里先删中文再粘贴，编辑器里原地替换 | — | — | — | ❌ 要手动删 |
| 语音输入直出英文 | ✅ 说中文 → 译文直接打进输入框 | — | — | — | — |
| Windows | ✅ 单文件 exe（x64 / ARM64） | — | 部分（Pot） | ✅ 浏览器内 | — |
| 代码块保护 | ✅ 占位符回填 | ✅ 占位符 | ❌ | ❌ | — |
| 换肤 | ✅ 4 套 | — | — | — | — |

> 对比基于各产品公开资料（2026-12），仅作参考。我们在公开渠道没有找到「悬浮胶囊 + AI Coding Agent 专用 prompt 优化 + 本地模型自动跟随 + 全功能开源」完全同款的项目——如果你知道，欢迎提 Issue 告诉我们。

## 快速开始

### 🍎 macOS

> macOS 14 及以上，Apple 芯片 / Intel 通用

1. 从 [Releases](https://github.com/0xAmoxicillin/PromptEN/releases/latest) 下载 `PromptEN-1.4.0-macOS-universal.zip`，解压后把 `PromptEN.app` 拖进「应用程序」
2. 首次打开若提示「无法验证开发者」（开源项目，未做 Apple 公证）：到 **系统设置 › 隐私与安全性** 底部点「仍要打开」，或执行

   ```bash
   xattr -dr com.apple.quarantine /Applications/PromptEN.app
   ```

3. 按提示授权：
   - **辅助功能**（替换原文、语音直接打字、右 ⌥ 语音键都需要）：系统设置 › 隐私与安全性 › 辅助功能 › 打开 PromptEN
   - **麦克风** 和 **语音识别**：第一次用语音输入时弹窗，点「允许」
   - **屏幕录制**：第一次用截图翻译时弹窗，到 **系统设置 › 隐私与安全性 › 录屏与系统录音** 打开 PromptEN（授权后若无效请重新打开 PromptEN）
4. 模型后端：本机装了 Magpie 会自动跟随；没有的话，第一次启动会自动打开设置页，选 **OpenAI 兼容 / Gemini / Claude** 并填入 API Key（见下方「配置」）
5. 屏幕上出现灵动岛胶囊，菜单栏出现双气泡图标，就可以用了

### 🪟 Windows

> Windows 10 / 11，x64 或 ARM64（骁龙）

1. 从 [Releases](https://github.com/0xAmoxicillin/PromptEN/releases/latest) 下载 `PromptEN-1.4.0-Windows-x64.zip`（骁龙笔记本选 `arm64`），解压后双击 `PromptEN.exe`，无需安装 .NET
2. 若出现 SmartScreen 提示：点「更多信息 › 仍要运行」（开源项目，暂无代码签名证书）
3. 屏幕顶部出现灵动岛胶囊，托盘里有 PromptEN 图标
4. 模型后端：本机没有 Magpie 时，第一次启动会自动打开设置页，选 **OpenAI 兼容 / Gemini / Claude** 并填入 API Key
5. 语音输入优先使用 Windows 桌面语音识别（离线、无需打包）；没有对应桌面语音包时会自动回退到 Windows 听写。建议在 **设置 › 时间和语言 › 语言和区域 › 中文(简体) › 语言选项** 装好「语音识别」，并在 **设置 › 隐私和安全性 › 语音** 打开「联机语音识别」
6. 截图翻译使用 Windows 自带的 OCR 引擎（`Windows.Media.Ocr`，本机离线识别）；如果系统没有中文 OCR 语言包，到 **设置 › 时间和语言 › 语言和区域 › 中文(简体) › 语言选项** 安装「光学字符识别」

### 从源码构建

```zsh
# macOS
./build.sh                          # 本机架构 → PromptEN.app
ARCHS="arm64 x86_64" ./build.sh     # 通用二进制（Release 用这个）
./Tests/run.sh                      # 逻辑测试

# Windows（.NET 10 SDK；在 macOS / Linux 上也能编译）
dotnet test windows/tests/PromptEN.Core.Tests
dotnet publish windows/src/PromptEN -c Release -r win-x64 --self-contained -p:PublishSingleFile=true
```

## 使用方法

### ✂️ 秒译 · 替换原文（最常用）

1. 在 Claude Code / Codex 的输入框里直接写中文
2. 选中这段中文，复制
3. 点一下胶囊上的 **「秒译 → 英语」**，或按 `⌘⇧R`（Windows：`Ctrl+Alt+R`）
4. 胶囊变绿 `✓ 已替换为英语`：中文已经被删掉，地道英文就在原处，直接回车发送

在编辑器、浏览器输入框和其他软件里同样适用：终端与 VS Code 系编辑器（VS Code / Cursor / Windsurf / Trae / Kiro / Qoder / Antigravity / CodeBuddy…）先删掉原文再粘贴，其他软件则直接替换选中的原文（读不到输入框的应用会尽力粘贴替换）。不想让它改动原文，可以在 **设置 › 语音输入 · 自动替换** 里关掉「秒译后自动替换原文」。复制 Agent 的英文回复再秒译，则得到中文译文（放在剪贴板，不会动你的输入框）。

### 🎙 语音输入

| 方式 | macOS | Windows |
| --- | --- | --- |
| 按住说话，松开就输入 | 按住 **右 ⌥** | 按住 **右 Ctrl** |
| 免提（停顿 10 秒自动结束） | 轻按一下 **右 ⌥** | 轻按一下 **右 Ctrl** |
| 鼠标 | 点胶囊上的 🎙 | 点胶囊上的 🎙 |
| 说到一半想放弃 | 点胶囊上的 ✕ | 点胶囊上的 ✕ |

展开输入框里也有 🎙：说的话先填进输入框并翻译，看一眼再「切回粘贴」。语音键、说话语言、是否先翻译都能在设置里改（右 ⌥ / 右 Ctrl 和别的键一起按时不会触发，不影响你的组合键）。

### 📷 截图翻译（无法复制的文字）

适合翻译 PDF / 图片里的英文、报错弹窗、终端截图、网页或视频里的文字：

1. 按 `⌃⌥S`（Windows：`Ctrl+Alt+S`），或点展开输入框顶栏的 📷 / 托盘（菜单栏）菜单里的「截图翻译」
2. 屏幕变暗后，按住鼠标左键拖拽框选要翻译的文字区域（右键或 `Esc` 取消）
3. 松开后本机 OCR 立即识别（macOS 用 Vision，Windows 用系统 OCR），识别结果自动填进输入框并开始翻译
4. 识别结果可以像正常输入一样修改、重试，翻译完可直接「复制」或「切回粘贴」

截图临时文件只在本机内存/临时目录中处理，OCR 完成即删除，不会上传图片；只有识别出的文字会按你配置的翻译接口发送。

### ⌨️ 快捷键

| 操作 | macOS | Windows |
| --- | --- | --- |
| 展开 / 收起输入框 | `⌘⇧E`（可换） | `Ctrl+Alt+E`（可换） |
| 秒译剪贴板 · 替换原文 | `⌘⇧R`（可换） | `Ctrl+Alt+R`（可换） |
| 语音输入 | 右 `⌥`（可换 `⌥Space` 等） | 右 `Ctrl`（可换 `Ctrl+Alt+Space` 等） |
| 截图翻译（OCR） | `⌃⌥S`（可换） | `Ctrl+Alt+S`（可换） |
| 翻译 / 换行 | `Enter` / `Shift+Enter` | `Enter` / `Shift+Enter` |
| 清空 / 收起 | `Esc` | `Esc` |
| 彻底隐藏 | `⌘W` | 胶囊上的 ✕ / 托盘菜单 |

## 配置

- **Magpie 跟随（默认）**：自动读取 `~/.config/magpie/gateway.json` 的端口与 `caller-keys.json` 的密钥（Windows 为 `%USERPROFILE%\.config\magpie`），跟随本机局域网 IP，离线自动回退 `127.0.0.1` 并绕过系统代理
- **自定义中转 / OpenAI 兼容 · Gemini · Claude**：在设置里填 Base URL、API Key、Model，可一键「测试连接」
- **快捷键**：设置里可自由更换 **展开 / 收起输入框、秒译 · 替换原文、语音识别、截图翻译** 的快捷键（多组预设，均可关闭），改完立即生效
- **语音输入 · 自动替换**：语音键、说话语言、说完是否先翻译、秒译后是否替换原文、「切回粘贴」是否直接粘贴
- **皮肤与行为**：黑曜石 / 熔金 / 极光 / 霓虹；静默预推理、双路竞速、粘贴自动翻译、失焦隐藏、开机自启（Windows）等

## 隐私与安全

- 无遥测、无自建服务器：翻译请求只发往你在设置里配置的接口
- API Key：macOS 存在登录钥匙串（Keychain），Windows 用 DPAPI 加密后存在本机，绝不明文落盘
- 语音：macOS 优先在本机离线识别；Windows 听写由微软的联机语音识别完成（系统设置里可随时关闭）。录音只在你按下语音键期间进行，不保存
- 截图翻译：截图只在选中区域时临时生成，OCR 完成立即删除；macOS 使用本机 Vision、Windows 使用本机 Windows OCR，图片不会上传，只有识别出的文字按你配置的翻译接口发送
- 剪贴板：语音输入结束后，译文（或原话）默认留在剪贴板里，方便你直接再次粘贴；秒译 / 替换原文也会把译文写回剪贴板
- 替换原文只在「你在当前应用里复制了这段文字」时才会删除原文，复制的已是目标语言时绝不删除
- 翻译历史仅保存在本地（最多 15 条）

## 项目结构

```
PromptEN/
├── Sources/                    # macOS 版（Swift，零第三方依赖）
│   ├── AppMain.swift           # 悬浮面板、菜单栏、全局快捷键、辅助功能授权
│   ├── Views.swift · VoiceUI.swift · DynamicIslandMascotView.swift   # 界面、皮肤、灵动岛、像素小螃蟹
│   ├── TranslatorViewModel.swift   # 状态机、秒译与替换、语音输入、预推理、历史
│   ├── VoiceInput.swift · VoiceTrigger.swift   # 语音识别、右 ⌥ 语音键
│   ├── TextInjector.swift      # 替换原文：终端退格 + 粘贴、辅助功能定位选区、剪贴板写入
│   ├── ScreenshotOCR.swift     # 截图翻译：screencapture 框选 + Vision 本机 OCR + 行排序
│   ├── APIClient.swift · Models.swift · MagpieDiscovery.swift · HotkeyManager.swift · BrandLogo.swift
├── Tests/                      # macOS 逻辑测试（./Tests/run.sh）
├── windows/                    # Windows 版（.NET 10）
│   ├── src/PromptEN.Core/      # 跨平台核心：语言规则、提示词、API 协议、设置（Generated/ 由脚本从 Swift 生成）
│   ├── src/PromptEN/           # WPF 应用：胶囊、输入框、托盘、热键、听写、UI Automation、--selftest
│   ├── tests/PromptEN.Core.Tests/   # 103 个 xUnit 测试
│   └── tools/sync_from_macos.py     # 让两端提示词 / 皮肤保持一致
├── .github/workflows/          # CI（ci.yml）与发布（release.yml）
├── Assets/ · docs/             # 图标、截图、GIF、发布说明
├── build.sh · VERSION · LICENSE
└── README.md
```

## 开发与 CI

- 每次 push / PR：macOS 跑逻辑测试 + 通用二进制构建 + 签名校验；Windows 跑提示词一致性检查、103 个单元测试、x64 / ARM64 单文件发布，并用 `PromptEN.exe --selftest` 把每个界面状态渲染成截图存为构件
- 推送 `v*` 标签：复用同一套构建，生成 SHA256 校验和，自动创建 GitHub Release 草稿；传好演示视频、核对校验和后再正式发布
- 只改 `docs/` 或 Markdown 的提交不触发构建
- 改了 Swift 里的提示词或皮肤？运行 `python3 windows/tools/sync_from_macos.py` 同步到 Windows，CI 会检查两边是否一致

## 已知限制 / Roadmap

- 两端都未做商业签名：macOS 首次打开要点「仍要打开」，Windows 可能出现 SmartScreen 提示
- Windows 语音输入依赖系统听写（需联网）；离线识别引擎在计划中
- 欢迎 PR / Issue：Linux 版、更多皮肤、更多语音引擎

## 贡献

欢迎 Issue、PR、Star ⭐！提交前请确认 `./Tests/run.sh`、`./build.sh` 和 `dotnet test windows/tests/PromptEN.Core.Tests` 都能通过。

## License

[MIT](LICENSE) © PromptEN Contributors

---

## English

**PromptEN** is a tiny floating translator for AI coding agents (Claude Code, OpenAI Codex, Google Gemini) on **macOS and Windows**. *Think in any language, prompt in English — all-language support, not just Chinese ↔ English.*

**Why PromptEN?** Talking to overseas agents in Chinese often gives weaker results (their training data and prompt habits are English-first, and some services restrict non-English input), while copying every prompt into a web translator and back is slow, breaks your flow and clobbers the clipboard. PromptEN fixes both:

- **All-language support** — 20+ languages auto-detected and translated both ways: Chinese → idiomatic engineering English, any foreign language → Chinese, plus any custom target language.
- **Instant replace in place** — copy the Chinese you just typed in Claude Code, hit the capsule (or `⌘⇧R` / `Ctrl+Alt+R`): the Chinese is deleted and idiomatic US engineering English takes its place. In editors the selection is replaced; works in terminals, VS Code-family editors and most other apps.
- **Voice input** — hold right Option (Windows: right Ctrl), speak Chinese, release: the translation is typed into the focused input. Tap for hands-free (10 s silence auto-stop); long dictation is stitched automatically. Filler words are dropped; the result stays on your clipboard so you can paste it again.
- **Screenshot OCR translation** — for text you cannot copy, press `⌃⌥S` (Windows: `Ctrl+Alt+S`) or click the camera icon, drag over the screen region: on-device OCR (macOS Vision / Windows OCR) recognises it and translates the text immediately. The screenshot is temporary and never uploaded.
- **History & skins** — load / copy / delete / clear history entries, 4 skins, agent-specific prompt rules, `CodeLiteralShield` for code blocks, streaming with hedged requests, Magpie LAN gateway / any OpenAI-compatible relay / Gemini / Claude.
- macOS + Windows (x64 / ARM64) · MIT open source · keys live in the macOS Keychain / Windows DPAPI · no telemetry.

Download: [Releases](https://github.com/0xAmoxicillin/PromptEN/releases/latest)

## Star History

<a href="https://www.star-history.com/#0xAmoxicillin/PromptEN&Date">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=0xAmoxicillin/PromptEN&type=Date&theme=dark" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=0xAmoxicillin/PromptEN&type=Date" />
   <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=0xAmoxicillin/PromptEN&type=Date" />
 </picture>
</a>
