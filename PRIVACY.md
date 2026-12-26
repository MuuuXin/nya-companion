# 数据与权限

若只想看动作，打开 `previews/index.html` 或独立动画调试器即可。两者都使用现有图集与模拟输入，无需接触真实 Codex 会话。

## 启动桌宠后

| 来源 | 用途 | 可见内容 |
| --- | --- | --- |
| Codex 的 `sessions` 目录 | 读取会话日志的新增记录与最近历史，判断运行、结束、额度及上下文用量 | 文件可能含对话正文、工具输入与输出。解析器会读取日志字节，桌宠只展示活动状态与相关信息。 |
| `state_5.sqlite`、`.codex-global-state.sqlite` | 只读查询活动会话、标题和日志路径 | 完成提示可能在屏幕上显示会话标题，分享屏幕前可从爪印菜单隐藏桌宠。 |
| `~/Library/Logs/com.openai.codex/` | 识别本机 Work 会话开关与窗口状态 | 日志可能包含敏感内容，反馈问题时请勿上传。 |
| Codex 桌面客户端自带的命令行程序 | 通过 `account/rateLimits/read` 补充额度信息 | CLI 使用本机已有登录状态，可能联网。桌宠无需用户另填 API 密钥。 |

默认使用 `~/.codex`，也可以通过 `CODEX_HOME` 指定目录。桌宠依赖客户端的本地文件结构，客户端更新后可能需要适配。隐藏窗口不等于停止读取，要停止监听请从菜单退出。

## 运行安装脚本后

安装会在当前用户的 Applications 目录放置应用，并为 `PermissionRequest` 和 `PreModelRequest` 添加本地命令。修改已有的 `hooks.json` 前，程序会在同一目录保存带随机名称的备份。备份也可能包含私密设置。

Hook 从标准输入获取事件，在本机写入会话和轮次标识、事件类型与时间，用于展示审批状态。它不会代替你批准操作。默认标记目录位于 `~/Library/Application Support/NyaCompanion/approvals`。窗口位置、偏好和选用的图集设置留在本机。

运行 `./uninstall.sh` 会移除相应的 Hook 命令并将应用移到废纸篓。偏好、历史备份和支持目录可能保留。不要把个人配置文件、备份或支持目录随问题报告上传。

## 核查实现

[会话监听](src/codex/RolloutMonitor.swift) · [状态读取](src/quota/ContextUsage.swift) · [CLI 查询](src/quota/AccountQuota.swift) · [审批联动](src/codex/ApprovalHooks.swift) · [安装脚本](install.sh)
