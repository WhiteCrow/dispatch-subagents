# Antigravity CLI（`agy`，Gemini 系）

## 它是什么

`agy` 是单个 Go 可执行文件（`~/.local/bin/agy`）。`-p` 非交互模式就是这个进程自己：它在进程内启动一个只监听本机回环端口的
language server，再用登录令牌（钥匙串，和桌面 App 同一套账号体系）调 Google 的 Cloud Code 后端。没有 API key，也没有另起的服务进程。

## 模型与推理强度（2026-10-09 实测）

- **默认模型 `gemini-3.8-flash-high`**，`-high` 就是 Gemini 3.8 Flash 的最高推理档（只有 low / medium / high）。
- **档位写在模型名里，不要再传 `--effort`**：`--model gemini-3.8-flash-high --effort max` 报 `conflicts with --effort`；
  `--model gemini-3.8-flash --effort max` 报 `has no "max" effort`。
- 可用模型：`agy models`。用户指定别的就按用户的（如 `gemini-3.1-pro-high`）。
- **权限全开**：`--dangerously-skip-permissions`（自动批准所有工具调用）。写路径只能靠任务说明的白名单约束，结果回来时查越界。

## 派发前查余量（批量派发必做）

```bash
~/.claude/skills/dispatch-subagents/scripts/agy-quota.sh [gemini|3p]
```

- 底层是 `agy -p "/usage"`：不调用模型，不耗额度。`--output-format json` 带 `remaining_fraction`（0–1）和 `reset_time`（UTC）。
- 额度分两组，**同组模型共用**：`gemini`（Gemini Flash、Pro）和 `3p`（Claude 和 GPT 模型）。每组有 5 小时和每周两个窗口。
- **5 小时窗口剩余低于 5%，或每周窗口剩余低于 1% 时，脚本输出 `LOW` 并以退出码 3 结束**（`AGY_QUOTA_MIN_5H`、`AGY_QUOTA_MIN_WEEKLY` 可调）。这时不派新任务，告诉用户各窗口剩余和重置时间。退出码 2 是查不到额度（多半要重新登录）。
- 批量派发前查一次，一批跑完、续作前也看一眼（续作要用同一会话，额度不够会中途被打断）。单个小任务可以不查。
- 任务失败时先看 `.json` 的 `error` 字段，怀疑是额度就查 `/usage`，别连续重试。

## 调用

```bash
AGY_DIR=<scratchpad>/<任务> ~/.claude/skills/dispatch-subagents/scripts/agy-run.sh <任务名> <工作目录> <任务说明文件> [模型]
```

脚本先 `cd` 到工作目录，再调用
`agy --model <模型> --dangerously-skip-permissions --output-format json --log-file <日志> [--conversation <id>] -p "<任务说明>" < /dev/null`。

- **`-p` 必须放最后**：它把紧跟的参数当 prompt。
- 输出 `<任务名>.json`：`conversation_id`、`status`（`SUCCESS` / `ERROR`）、`response`（最终回复）、`usage`（含 `thinking_tokens`）。
- `<任务名>.log` 是运行日志，边做边写，作为心跳和监控的活动信号。
- 结束时向 `events.log` 追加 `DONE <任务名> HH:MM rc=<n> status=<…> cid=<会话号>`。
- 启动方式按 SKILL.md“启动”。监控：进程号 `pgrep -f -- "--log-file .*<任务名>.log" | head -1`，活动路径传 `<任务名>.log`，用 `watch-subagent.sh`。

## 续作（同一会话）

```bash
AGY_CONVERSATION=<上一轮的 conversation_id> AGY_DIR=<同一目录> \
  ~/.claude/skills/dispatch-subagents/scripts/agy-run.sh <新任务名，如 foo-r2> <同一工作目录> <意见文件> [同一模型]
```

- 会话号取自上一轮 `.json` 的 `conversation_id`（也在 `events.log` 的 `cid=`）。每一轮用新的任务名，旧轮输出留档。
- **会话号失效时 agy 不报错，悄悄新开一个会话**。脚本会比对返回的会话号，不一致就在 `DONE` 行末尾加 `LOST-SESSION`。看到它就停下来，不要把这一轮当作续作。
- 续作沿用派发时的模型。上一轮还在跑时不要续；先确认进程已退出。

## 常见故障

- `User location is not supported for the API use`（400）：账号或令牌状态问题。请用户在 agy 交互界面 `/logout` 再 `/login`
  （不要代为输入任何凭据，也不要绕过地区检查）。令牌过期、权限范围不足同样处理。
- `-p` 模式不会问“是否信任此文件夹”。
