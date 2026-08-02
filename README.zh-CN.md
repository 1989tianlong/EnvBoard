# EnvBoard

<p align="center">
  <img src="docs/screenshots/icon.png" width="128" alt="EnvBoard 图标" />
</p>

<p align="center">
  <strong>macOS 原生工具：可视化管理 <code>~/.zshrc</code> 环境变量，安全编辑，保存后清晰生效。</strong>
</p>

<p align="center">
  <a href="README.md">English README</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-blue" alt="platform" />
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift" />
  <img src="https://img.shields.io/badge/UI-SwiftUI-purple" alt="SwiftUI" />
  <img src="https://img.shields.io/badge/license-MIT-green" alt="license" />
</p>

## 截图

| 总览 | 环境变量 |
|:---:|:---:|
| ![总览](docs/screenshots/01-overview.png) | ![环境变量](docs/screenshots/02-env.png) |

| 原始文件 | 备份 |
|:---:|:---:|
| ![原始文件](docs/screenshots/03-raw.png) | ![备份](docs/screenshots/04-backups.png) |

> 截图使用演示配置与假密钥，不包含真实个人隐私信息。

## 支持的系统

| 项目 | 要求 |
|------|------|
| 系统 | **macOS 14（Sonoma）** 及以上 |
| 芯片 | Apple Silicon / Intel |
| 配置文件 | 默认 `~/.zshrc` |
| 编译 | Xcode / Swift 6 工具链（源码构建时） |

## 使用的技术

- **Swift 6** + **SwiftUI** 原生界面
- **Swift Package Manager**
- 纯本地读写，**无联网、无埋点**
- `zsh -n` 语法检查（不执行配置）
- 演示 / 测试：`ENVBOARD_ZSHRC_PATH`、`--page=env|raw|backups`

## 已实现功能（MVP）

- 结构化展示 `export KEY=value`
- 环境变量新增 / 编辑 / 删除 / 注释禁用
- 密钥脱敏显示
- 外科手术式写回，尽量不破坏文件其余部分
- **安全的 `$` 处理**：双引号中保留可展开的 `$PATH` / `$HOME` / `$(…)`，不会写成 `\$PATH`
- **自动修复**历史错误的 `\$VAR` 转义（加载时提示，保存后写回磁盘）
- 保存前自动备份到 `~/.envboard/backups/`
- 原子写入 + `zsh -n`
- 保存并生效、复制 source、打开新终端
- 备份预览与一键恢复
- 原始文件只读预览

## 关于「生效」

| 层级 | 行为 |
|------|------|
| 保存 | 写入 `~/.zshrc`，新开终端自动加载 |
| 复制 source | 已打开终端粘贴执行 |
| 新终端 | 打开 Terminal.app |
| 保存并生效 | 语法检查 + 抽样验证 |

不会静默改写所有已存在 zsh 进程的内存环境。

## 安装与运行

```bash
git clone https://github.com/1989tianlong/EnvBoard.git
cd EnvBoard
swift run

# 打包 .app
chmod +x Scripts/make_app.sh
./Scripts/make_app.sh
cp -R .build/release/EnvBoard.app ~/Applications/
open ~/Applications/EnvBoard.app
```

无界面自检：

```bash
swift run EnvBoard --smoke
```

## 使用说明

1. **总览** 看诊断与统计  
2. **环境变量** 增删改 / 禁用  
3. **保存** 或 **保存并生效**  
4. 新开终端，或粘贴 `source`  
5. 出问题到 **备份** 回滚  

## 安全

- 完全离线  
- 备份目录权限收紧  
- 默认脱敏敏感 Key  
- 请勿公开含真实密钥的配置  

## 许可证

[MIT](LICENSE)
