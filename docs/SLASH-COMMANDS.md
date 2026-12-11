# 对话输入框命令

输入 `/` 查看当前入口的命令，↑↓ 选择、Tab 补全、Esc 收起。完整命令可直接 Return 执行；未写完整时 Return 补全当前候选。Shift-Return 换行，目标正文可以包含多行。

## Kimi

| 命令 | 行为 |
| --- | --- |
| `/goal <目标正文>` | 创建目标，再发送正文启动首轮；不更改现有审批权限 |
| `/goal` 或 `/goal status` | 查询目标、状态、轮数和 token 使用量 |
| `/goal pause` | 暂停后续目标续跑 |
| `/goal resume` | 请求服务端恢复目标，由服务端启动续跑，不额外发送第二条消息 |
| `/goal cancel` | 移除目标 |
| `/compact [保留要求]` | 请求压缩上下文，可说明需要保留的信息 |
| `/plan on`、`/plan off` | 显式开启或关闭计划模式 |
| `/help` | 显示上述命令 |

**自动压缩**：上下文余量弹层（模型/思考选择器旁）里每个会话可开「上下文将满时自动压缩」，阈值 50–95%（默认 80%）。任务空闲且用量达到阈值时自动走 `:compact` 路由，完成后自动发送「继续」；压缩失败或压缩后仍超阈值不会重复触发（仅当用量超过上次尝试值才再触发）。手动 `/compact` 与自动压缩的反馈文案可区分。

例如：

```text
/goal 修复会话历史滚动卡顿，保留完整消息，验证阅读位置不跳动
/compact 保留已验证的结论、未完成事项和相关文件路径
```

以保留字开头的目标使用 `/goal -- <正文>`。此入口不提供 `replace`、`next`；会提示保留原草稿，不会将它们误当成新目标。

存在活动目标时，输入框上方常驻一行指示条：目标正文、状态、轮数和 token 使用量。选中会话、执行目标命令或收到 `goal.updated` 事件时刷新；读取失败保留上次结果，不作为会话错误提示。

压缩、开始/恢复目标及切换计划模式要求会话空闲。暂停或取消目标不会在客户端自动中断当前轮次；如需立即中断，使用已有的停止按钮。携带附件的命令会提示先移除附件。

命令请求成功后才清空原草稿，不覆盖等待期间新输入的内容。若目标已经创建，但首条消息发送失败或结果未知，输入框保留目标正文，并提示先检查会话；不会自动再次创建目标或重放消息。HTTP 接收压缩请求不表示压缩已完成。

## 原生 Agent

命令列表以运行时上报的 `available_commands_update` 为准（桥接协议 v19 起每条另带 `runnable`，标明 Perch 在这里能不能真的执行它）。面板只列 `runnable` 的命令；手动输入一条不能执行的命令会得到明确提示，草稿保留，不会把文字交给模型。

| 运行时 | 上报来源 | 执行方式 | 面板里能看到的 |
| --- | --- | --- | --- |
| dsh / kimi / agy（ACP） | Agent 的 `available_commands_update`（含 `input.hint`） | 随消息发送：客户端把 `/name 参数` 作为普通 prompt 发出，由 Agent 识别命令前缀 | 上报的全部命令 |
| OMP | 运行时事件 | 桥接的 `command` 路由，只有无参数 `/compact` 有 RPC | 只有 `/compact` |
| Codex | 无事件，桥接自行声明 | `thread/compact/start` | 只有 `/compact` |
| Claude Code / Qoder | 所用 SDK 面没有命令枚举接口，不上报 | — | 无（面板为空） |

ACP 的依据：[ACP v1 Slash Commands](https://agentclientprotocol.com/protocol/v1/slash-commands)——命令作为常规 prompt 请求的内容发送，Agent 识别命令前缀；因此对 ACP 会话，桥接的 `command` 路由只回「该 Agent 的命令随消息一起发送，请直接发送 /name」，不会另起一条命令。

OMP 18.1.16 的 `/goal` 仅有 TUI handler，没有 RPC/text handler，因此不在 RPC 可用命令列表中。手动输入 `/goal` 会保留草稿并提示使用终端或 Kimi；不会作为普通提示词交给模型。Qoder/dsh 未开放目标命令时同样如此。`/compact` 目前不接受参数（桥接与客户端都明确拒绝）。

## 协议与验证边界

Kimi 映射依据 0.43.0 的 KAP 路由与协议：`GET /sessions/{id}/goal`、`POST /sessions/{id}/profile` 的 `agent_config`，以及 `POST /sessions/{id}:compact` 的 `instruction`。创建目标后另走已有的 `/prompts` 发送链；恢复目标的 profile 路由本身负责启动续跑。

OMP 边界依据 [18.1.16 RPC 文档](https://github.com/can1357/oh-my-pi/blob/v18.1.16/docs/rpc.md) 及该版本 `builtin-modes.ts`、`available-commands.ts` 的 handler 筛选。

核心解析与 HTTP 路由、草稿、会话隔离有回归检查。Linux 执行使用独立平台适配副本；macOS AppKit 键盘交互与真实 Kimi 服务的目标续跑仍需现场验收。
