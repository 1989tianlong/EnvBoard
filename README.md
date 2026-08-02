# EnvBoard

<p align="center">
  <img src="docs/screenshots/icon.png" width="128" alt="EnvBoard icon" />
</p>

<p align="center">
  <strong>A native macOS app to view, edit, and safely apply your <code>~/.zshrc</code> environment variables.</strong>
</p>

<p align="center">
  <a href="#english">English</a> ·
  <a href="#中文">中文</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-blue" alt="platform" />
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift" />
  <img src="https://img.shields.io/badge/UI-SwiftUI-purple" alt="SwiftUI" />
  <img src="https://img.shields.io/badge/license-MIT-green" alt="license" />
</p>

---

<a id="english"></a>

## English

EnvBoard helps you manage shell environment variables without hand-editing a messy `.zshrc`.  
Change a variable, save with automatic backup and syntax check, then apply it in a clear, honest way.

### Screenshots

| Overview | Environment variables |
|:---:|:---:|
| ![Overview](docs/screenshots/01-overview.png) | ![Env](docs/screenshots/02-env.png) |

| Raw file | Backups |
|:---:|:---:|
| ![Raw](docs/screenshots/03-raw.png) | ![Backups](docs/screenshots/04-backups.png) |

> Screenshots use a **demo** config file with fake keys only — no personal secrets.

### Supported systems

| Item | Requirement |
|------|-------------|
| OS | **macOS 14 (Sonoma)** or later |
| CPU | Apple Silicon or Intel |
| Shell file | `~/.zshrc` (default) |
| Build tools | Xcode / Swift 6 toolchain (to build from source) |

### Tech stack

- **Swift 6** + **SwiftUI** (native macOS app)
- **Swift Package Manager** (no CocoaPods / SPM app template required)
- Local file I/O only — **no network, no telemetry**
- Validation via `zsh -n` (syntax check, does not execute your config)
- Optional demo/test override: `ENVBOARD_ZSHRC_PATH`

### Features (MVP)

- Load and visualize `export KEY=value` entries from `~/.zshrc`
- **Add / edit / delete / comment-disable** environment variables
- **Sensitive value masking** (API keys, tokens, etc.)
- **Surgical write-back** — only touch changed lines; keep the rest of the file intact
- **Safe `$` handling** — preserves expandable `$PATH` / `$HOME` / `$(…)` in double quotes (does not write `\$PATH`)
- **Auto-repair** of previously over-escaped `\$VAR` lines on load (save to persist)
- **Auto backup** before save → `~/.envboard/backups/`
- **Atomic write** + `zsh -n` syntax check
- **Save & apply**: sample verification after source, copy `source` command, open a new Terminal
- **Backup list** with preview and one-click restore
- Read-only **raw file** view with search
- Managed blocks (e.g. conda-style markers) are flagged carefully

### About “applying” changes

| Level | What happens |
|-------|----------------|
| Save | Writes `~/.zshrc` — **new terminals** pick it up automatically |
| Copy source | Paste `source ~/.zshrc` into an already open terminal |
| New Terminal | Opens a new Terminal.app window |
| Save & apply | Syntax check + sample env verification after sourcing |

EnvBoard does **not** silently rewrite the memory of every running zsh process — that is a real shell limitation, and we stay honest about it.

### Install & run

#### Option A — build from source

```bash
git clone https://github.com/1989tianlong/EnvBoard.git
cd EnvBoard

# Debug run
swift run

# Release .app
chmod +x Scripts/make_app.sh
./Scripts/make_app.sh
open .build/release/EnvBoard.app
```

Install to your user Applications folder:

```bash
cp -R .build/release/EnvBoard.app ~/Applications/
open ~/Applications/EnvBoard.app
```

#### Option B — headless self-check

```bash
swift run EnvBoard --smoke
```

### Usage tips

1. Open EnvBoard → review **Overview** diagnostics (duplicate PATH, etc.).
2. Go to **Environment variables** → add / edit / disable entries.
3. Click **Save** or **Save & apply** (auto-backup + syntax check).
4. Open a **new terminal**, or paste the copied `source` command into an existing one.
5. If something goes wrong → **Backups** → restore.

### Project layout

```text
EnvBoard/
├── Package.swift
├── Scripts/make_app.sh          # Build & assemble .app
├── Tools/make_icon.swift        # macOS squircle icon generator
├── Resources/                   # App icon assets
├── Sources/EnvBoard/
│   ├── EnvBoardApp.swift
│   ├── Models/
│   ├── Core/                    # Parser, writer, backup, activate, store
│   └── Views/
└── docs/
    ├── fixtures/demo.zshrc      # Safe demo config for screenshots
    └── screenshots/
```

### Security & privacy

- Runs **entirely offline**
- Backups directory `~/.envboard` uses restrictive permissions (`0700` / `0600`)
- Sensitive keys are masked by default in the UI
- Never commit your real `~/.zshrc` if it contains secrets

### Roadmap (ideas)

- PATH doctor (dedupe / reorder / dead paths)
- Diff preview before save
- Alias & function management
- Menu bar quick access
- Split config into modular files

### License

[MIT](LICENSE)

### Contributing

Issues and PRs are welcome. Please avoid attaching real shell configs that contain API keys or tokens.

---

<a id="中文"></a>

## 中文

EnvBoard 是一款 **macOS 原生** `.zshrc` 管理工具：可视化查看 / 编辑环境变量，保存前自动备份并做语法检查，用清晰可预期的方式让配置生效。

### 截图

| 总览 | 环境变量 |
|:---:|:---:|
| ![总览](docs/screenshots/01-overview.png) | ![环境变量](docs/screenshots/02-env.png) |

| 原始文件 | 备份 |
|:---:|:---:|
| ![原始文件](docs/screenshots/03-raw.png) | ![备份](docs/screenshots/04-backups.png) |

> 截图使用 **演示配置** 与假密钥，不包含真实个人隐私信息。

### 支持的系统

| 项目 | 要求 |
|------|------|
| 系统 | **macOS 14（Sonoma）** 及以上 |
| 芯片 | Apple Silicon / Intel |
| 配置文件 | 默认 `~/.zshrc` |
| 编译 | Xcode / Swift 6 工具链（源码构建时） |

### 使用的技术

- **Swift 6** + **SwiftUI** 原生界面
- **Swift Package Manager** 工程
- 纯本地读写，**无联网、无埋点**
- 通过 `zsh -n` 做语法检查（不执行配置）
- 演示 / 测试可用环境变量：`ENVBOARD_ZSHRC_PATH`

### 已实现功能（MVP）

- 加载并结构化展示 `export KEY=value`
- 环境变量 **新增 / 编辑 / 删除 / 注释禁用**
- **密钥脱敏**显示
- **外科手术式写回**：只改相关行，尽量保留其余内容
- 保存前 **自动备份** 到 `~/.envboard/backups/`
- **原子写入** + `zsh -n` 语法检查
- **保存并生效**：抽样验证、复制 `source`、打开新终端
- **备份列表** 预览与一键恢复
- 原始文件只读预览与搜索
- 识别托管区块（如 conda 风格标记）

### 关于「生效」

| 层级 | 行为 |
|------|------|
| 保存 | 写入 `~/.zshrc`，**新开终端**自动加载 |
| 复制 source | 在已打开的终端粘贴执行 |
| 新终端 | 打开 Terminal.app 新窗口 |
| 保存并生效 | 语法检查 + source 后抽样验证 |

应用**不会**悄悄改写所有已存在 zsh 进程的内存环境——这是 shell 的真实限制。

### 安装与运行

#### 方式 A：源码构建

```bash
git clone https://github.com/1989tianlong/EnvBoard.git
cd EnvBoard

swift run

chmod +x Scripts/make_app.sh
./Scripts/make_app.sh
open .build/release/EnvBoard.app
```

安装到用户应用程序目录：

```bash
cp -R .build/release/EnvBoard.app ~/Applications/
open ~/Applications/EnvBoard.app
```

#### 方式 B：无界面自检

```bash
swift run EnvBoard --smoke
```

### 使用说明

1. 打开 EnvBoard，在 **总览** 查看诊断信息（如重复 PATH）。
2. 进入 **环境变量** 进行增删改 / 禁用。
3. 点击 **保存** 或 **保存并生效**（自动备份 + 语法检查）。
4. **新开终端**，或对旧终端粘贴 `source` 命令。
5. 出问题去 **备份** 一键回滚。

### 安全与隐私

- 完全离线运行
- 备份目录权限收紧（`0700` / `0600`）
- 界面默认脱敏敏感 Key
- 请勿把含有真实密钥的 `.zshrc` 提交到公开仓库

### 后续规划

- PATH 医生（去重 / 排序 / 失效路径）
- 保存前 Diff 预览
- Alias / Function 管理
- 菜单栏快捷入口
- 配置拆分迁移向导

### 许可证

[MIT](LICENSE)

### 参与贡献

欢迎 Issue 与 PR。请勿上传包含真实 API Key / Token 的配置文件。
