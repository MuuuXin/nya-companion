# NyaCompanion

<p align="center">
  <img src="previews/typing.gif" width="29%" alt="工作时坐在电脑前敲键盘">
  <img src="previews/swing.gif" width="29%" alt="躺在懒人沙发上交替摆腿">
  <img src="previews/gaze.gif" width="29%" alt="待机时左右张望，偶尔眨眼">
</p>

NyaCompanion 是一只陪你写代码的 macOS 桌宠。她随 Codex 的工作状态敲键盘、等待审批、提醒任务完成，额度耗尽时会躺进懒人沙发。鼠标轻点或来回摸头时，手上的工作仍会继续。

An interactive desktop pet for Codex on macOS. She types while you work, lets you know when a task needs approval, and curls up on her beanbag when you run out of quota.

这是一个独立的个人项目，与 OpenAI 无隶属或赞助关系。

[子代理动画预览](previews/helpers.gif) · [使用说明](docs/usage.md#子代理)

**想先看动画？** 下载源码并解压，在浏览器中打开 [previews/index.html](previews/index.html)，按空格播放，左右方向键逐帧查看。无需连接真实会话。

**运行前请先看[数据与权限](PRIVACY.md)。** 桌宠会读取本机客户端日志和状态数据库，可能显示任务标题，也可能通过客户端查询账户额度。直接构建不会写入 Codex Hooks。

## 碳基小模型子代理的话

本项目旨在以轻量化的桌宠 app 指示 codex 工作情况

美术资产由 ChatGPT 相关服务提供，并由碳基小模型 MuuuXin 监修，以保证一致性与连贯

若非 Mac 用户希望使用该 app ，建议求助 codex

## 第一次运行

在 Mac 上安装 Xcode 命令行工具或 Xcode。工程的最低运行目标是 macOS 13，编译需要 macOS 26 或更新的 SDK。打包时使用的是 Apple 芯片 Mac、Swift 6.4.2 和 macOS 27.2 SDK。

打开终端，输入 `cd` 并加一个空格，把包含 `Package.swift` 的解压目录拖进去，回车。然后执行以下命令。

```sh
./build.sh
open "dist/NyaCompanion.app"
```

如果缺少编译工具，先执行 `xcode-select --install`。如果解压工具没有保留可执行权限，执行 `chmod +x ./*.sh scripts/review.sh tools/animation-debugger/build.sh`。常规构建使用自带的图集，无需安装 Node.js 或下载 Swift 第三方依赖。

NyaCompanion 在菜单栏显示爪印。试运行不会注册 Codex Hooks。要连接审批状态，请先从爪印菜单退出试运行的桌宠，再按[安装说明](docs/usage.md#构建与安装)执行安装。安装会将应用复制到当前用户的 Applications 目录，更新本机 Codex 的 hooks.json，并设置透明头像。如果电脑上已有同标识的 NyaCompanion，安装会替换它。

## 验证与调试

```sh
./test.sh
./dist/NyaCompanion.app/Contents/MacOS/NyaCompanion --validate-bundle
./tools/animation-debugger/build.sh
open "dist/NyaCompanion动画调试器.app"
```

调试器可逐帧播放动作、切换昼夜、模拟额度耗尽。它使用模拟输入，查看动画时无需真实会话。要修改动画可从 [透明源帧](assets) 和 [图集制作说明](docs/art.md) 开始。运行时图集已包含在 [resources](resources) 中。

## 工程入口

| 路径 | 内容 |
| --- | --- |
| [src/app](src/app) | 窗口、菜单、图标与额度显示 |
| [src/animation](src/animation) 和 [src/interaction](src/interaction) | 动画选帧、昼夜行为、摸头与拖动 |
| [src/codex](src/codex) 和 [src/quota](src/quota) | 本机工作状态、审批联动和额度判断 |
| [tests](tests) | 自动化测试及样例图集 |
| [scripts](scripts) | 重新打包图集、导出预览、设置自定图标 |
| [tools/animation-debugger](tools/animation-debugger) | 独立调试器 |

## 贡献者与授权

[MuuuXin](https://github.com/MuuuXin) 发起并维护本项目。OpenAI Codex 作为 AI 协作工具参与实现、动画工具和测试。详见[贡献者](CONTRIBUTORS.md)。

[安全问题反馈](SECURITY.md) · [使用说明](docs/usage.md) · [动画制作](docs/art.md)

本项目使用 [MIT + NO CLAUDE License（MITNC-1.0）](LICENSE) 公开源码。许可涵盖维护者有权许可的代码、文档和美术素材。第三方名称、商标和标识的权利归各自权利人所有，本项目不授予这些权利。

除许可第 2 条排除的主体外，你可以修改、分发和商用。复制或分发本项目或其实质性部分时，请保留版权和许可声明，衍生作品也须遵守第 2 条。独立用户使用工具的具体范围见第 2(c) 条。完整条款以 [LICENSE](LICENSE) 为准。
