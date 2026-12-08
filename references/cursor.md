# Cursor CLI（`cursor-agent`，Grok、Composer）

## 模型与上下文窗口

用户要求的默认配置是 **Grok 4.7 High、500k 上下文、Max 模式**。这个配置只能写在
`~/.cursor/cli-config.json` 里，**调用时绝不能传 `--model`**：

- `--model` 只接受模型名，不接受上下文、Max 模式等参数；方括号写法（`grok-4.7[context=500k]`、
  `grok-4.7-high[...]`）都会被拒。
- 只要传了 `--model`，CLI 就会把配置里的 Max 模式关掉；`--model grok-4.7` 还会自动落到 Fast 版。
- 因此不能用 Claude Code 的 Cursor 插件（它每次都强制加 `--model`，已卸载）；直接调命令行。
- 比较多个模型（评测）时才需要传 `--model`，那是 `subagent-benchmark` 的场景，评测接受 Max 模式被关掉。

配置应为（改前先备份原文件）：

```json
"selectedModel": {"modelId": "grok-4.7", "parameters": [
  {"id": "context", "value": "500k"},
  {"id": "reasoning_effort", "value": "high"},
  {"id": "fast", "value": "false"}]},
"modelParameters": {"grok-4.7": [ ...同上三项... ]},
"maxMode": true,
"model": {"modelId": "grok-4.7-high", "displayModelId": "grok-4.7-high",
          "displayName": "Grok 4.7  High", "displayNameShort": "Grok 4.7  High",
          "aliases": [], "maxMode": true}
```

每批任务开跑前、跑完后都用 `cursor-agent about` 确认显示 `Grok 4.7  High`（不是 Fast），并用
`python3 -c` 读配置确认 `selectedModel` 仍是 500k、`maxMode` 为 true。被改动就恢复后再派发。
可用模型名用 `cursor-agent models` 查。
这个配置会漂移：2026-10-02 实测 `cursor-agent about` 显示 `Grok 4.7 256K Medium`、`maxMode` 为 false（原因未查明）。
所以“开跑前核对”不能省，发现不一致先恢复再派发。

## 调用

```bash
cursor-agent -p --trust --force --output-format json \
  --workspace <仓库或 worktree 的绝对路径> "<任务说明>"
```

- 预计 20 分钟以内用 Bash 的 `run_in_background: true`；更长的用 `scripts/launchd-run.sh` 启动（见 SKILL.md“启动”）。
- 输出的 JSON 里有 `result`（子代理的最终回复）和 `session_id`。
- **新任务新开一个对话**（不带 `--resume`）；**返工和同类后续任务**用同一会话：
  `cursor-agent -p --trust --force --output-format json --workspace <同一路径> --resume=<session_id> "<意见>"`。
  续作前必须先拿到 `session_id`：空的 `--resume=` 会启动一个没有 TTY 的空任务。
- 要看 token 用量时改用 `--output-format stream-json`，最后一条 `type=="result"` 事件带 `usage`；日常不需要，计量见 `subagent-benchmark`。
- 断线后找会话：`~/.cursor/chats/$(md5 -qs <工作目录>)/<会话id>`（目录名是工作目录绝对路径的 md5）。

## 监控

用 `scripts/watch-subagent.sh`，见 `monitoring.md`：

```bash
PID=$(pgrep -f -- "--workspace <工作目录>" | head -1)
CHAT=~/.cursor/chats/$(md5 -qs <工作目录>)/        # 不要“取最新目录”：新会话几秒后才出现，会取到旧的
~/.claude/skills/dispatch-subagents/scripts/watch-subagent.sh "$PID" <工作目录> <间隔分钟> <静止分钟> "$CHAT"
```

续作用的会话号取会话目录名（`ls -t ~/.cursor/chats/$(md5 -qs <工作目录>)/ | head -1`，等于 JSON 里的 `session_id`）。

## 常见故障

- 报 “Authentication required”：请用户自己执行 `cursor-agent login`（不要代为输入任何凭据）。
  登录是否有效用 `cursor-agent status` 判断；`cursor-agent about` 在登录失效后仍会显示邮箱，不能作为依据。
- 输出里只有多次 “Connection lost / Retry” 并以 “RetriableError: Connection failed repeatedly” 结束：进程已退出、任务没做完。
  先看工作目录有没有改动，再用 `cursor-agent status` 查登录、`curl` 查网络；恢复后有改动就 `--resume` 续跑，没改动就重新派发。
- 经本地代理时报 “keepalive ping timed out after 5000ms”：CLI 把 HTTP/2 保活超时写死为 5 秒。在
  `~/.local/share/cursor-agent/versions/<当前版本>/index.js` 中把 `pingIntervalMs:5e3,pingTimeoutMs:5e3}`
  替换为 `pingIntervalMs:1e4,pingTimeoutMs:6e4}`（先备份为 `index.js.bak-keepalive`）。CLI 自动升级到新版本目录后
  补丁失效，需要对新目录重做。
