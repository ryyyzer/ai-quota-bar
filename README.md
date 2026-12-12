# AIQuotaBar

AIQuotaBar 是一款轻量原生 macOS 菜单栏工具，用于随时查看 AI 订阅的剩余额度和重置时间。

![AIQuotaBar 预览](docs/preview.png)

## 支持范围

- 当前仅支持 Antigravity CLI（`agy`）和 Codex（`codex`）。
- 当前仅支持运行 macOS 14 或更新版本的 Apple Silicon（M 系列芯片）Mac。不支持 Intel Mac 和 Windows。

## 主要特性

- 菜单栏只显示周剩余额度，点击展开圆环卡片，查看各额度窗口和重置时间。
- 仅安装一个 CLI 时，菜单栏和弹窗会自动隐藏未安装的一项。两个 CLI 都未安装时，两项都会提示找不到 CLI。
- 同时有 5h 和周额度时，卡片分左右两列显示圆环并省略免费重置次数，ChatGPT 仅有周额度时则在左侧显示重置时间和免费重置次数（如有），右侧显示周额度圆环。
- 剩余额度按绿、橙、红三档显示，每 10 分钟自动刷新，也可手动刷新。
- 支持开机自启。
- 本地只读调用 CLI。App 仅缓存展示所需的额度数据，不保存登录凭据，不监听网络端口。

## 安装

1. 在本机安装并登录 `codex`、`agy` 中至少一个，并确认对应 CLI 在终端可以正常取数。
2. 从 [GitHub Releases 下载 AIQuotaBar-v1.0.0-arm64.zip](https://github.com/ryyyzer/ai-quota-bar/releases/download/v1.0.0/AIQuotaBar-v1.0.0-arm64.zip)。解压后，将 `AIQuotaBar.app` 拖入 `/Applications`。
3. 首次跨机打开时，若系统提示「无法验证开发者」，确认安装包来自上述 Release 后，在终端执行以下命令，再打开 App。

   ```sh
   xattr -cr /Applications/AIQuotaBar.app
   ```

## 从源码构建

安装包含 Swift 的 macOS Command Line Tools，在仓库目录运行：

```sh
./scripts/build_app.sh
```

安装包输出到 `dist/AIQuotaBar.app`，脚本也会将 App 安装到 `/Applications`。
