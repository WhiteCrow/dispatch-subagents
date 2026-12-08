# OpenAI Codex CLI（`codex`，GPT 系）

## 登录与 provider

- 默认用 `codex login` 登录的 ChatGPT/Codex 账号。先确认已登录：`codex login status`；未登录或过期时请用户自己执行 `codex login`（不要代为输入任何凭据）。
- 额度用完会报 usage limit / rate limit 一类错误：停下来告诉用户，由用户决定等待还是换模型，不自行换 provider 或模型。
- 用自定义 model provider（自建网关、云厂商等）时：在 `~/.codex/config.toml` 里定义 provider 和 profile，派发时设
  `CODEX_PROFILE=<profile 名>`，`codex-run.sh` 会加根级 `--profile`。
  - **不要用子命令后的 `-c model_provider=...` 切 provider**：它会把根级 `-c` 整体覆盖，结果悄悄退回默认 provider。
  - 同一会话的续作（`resume`）要沿用派发时的 profile，会话不能跨 provider 续作。
  - 第三方 provider 的日志里，模型名只是请求时写的名字，无法证明背后真是该模型与档位。
- 每次派发后核对 provider：从 `.jsonl` 取 `thread_id`，在 `~/.codex/sessions/` 下找含该 id 的会话文件，确认 `"model_provider"`
  与预期一致（`grep -l <thread_id> ~/.codex/sessions/<年>/<月>/*/*.jsonl | head -1 | xargs grep -o '"model_provider":"[a-z]*"' | head -1`）。不一致立即停掉重派。
- `codex` 用 nvm 装时，launchd 任务的 PATH 必须含 nvm 的 node 目录（`launchd-run.sh` 已处理），否则任务秒退。
  PATH 里有多个 `codex` 时用 `CODEX_BIN=<绝对路径>` 指定。

## 模型与推理强度

- **默认模型 `gpt-6.1-sol`**；强度按用户最近的说法（见 SKILL.md“选谁”），没说时传 `high`。每次都显式传，不依赖 `~/.codex/config.toml`：
  `-m <模型> -c model_reasoning_effort='"<low|medium|high|xhigh|max|ultra>"'`（值按 TOML 解析，字符串要带内层双引号）。
  每个模型支持的档位看 `~/.codex/models_cache.json` 的 `supported_reasoning_levels`。
- **上下文窗口：luna 系模型 256k，其它（如 `gpt-6.1-sol`、`astra`）512k。** Codex 内置默认是 272k，不会自动变，所以每次显式传
  `-c model_context_window=<256000|512000>`；`codex-run.sh` 按模型名自动传，`CODEX_CONTEXT=<token数>` 可覆盖。手写命令和 resume 也带上。
  会话文件里的 `model_context_window` 是传入值的 95%，这是正常的有效窗口。别设得比 `max_context_window`（872000）大。
- **上下文到约 255k 时流会挂起**（2026-10-09 实测：只写空推理条目，token 不再增长）。派发和 resume 都加
  `-c model_auto_compact_token_limit=200000`；`codex-run.sh` 已带上，手写 resume 也要带。
- 可用模型名看 `~/.codex/models_cache.json` 的 `slug`。
- **新模型用不了先升级 CLI，不要换模型。** 事件流出现 “Model metadata for `<模型>` not found”、随后
  “not supported when using Codex with a ChatGPT account” 并退出码 1，多半是 CLI 太旧：`npm view @openai/codex version` 对比
  `codex --version`，`npm install -g @openai/codex@latest` 后重试。升级后仍不可用再告诉用户，不自作主张换模型。
- 批量派发前先花一次调用确认模型能用：
  `cd /tmp && codex exec -m <模型> -c model_reasoning_effort='"medium"' -s read-only --skip-git-repo-check "Reply with the single word OK." < /dev/null`

## 调用

用现成脚本，任务说明先写成文件（便于留档和返工对照）：

```bash
AGENT_DIR=<scratchpad>/<任务> [CODEX_PROFILE=<profile>] [CODEX_APPROVE_FOR_ME=1] \
  ~/.claude/skills/dispatch-subagents/scripts/codex-run.sh <任务名> <工作目录> <强度> <任务说明文件> [模型]
```

- 输出：`<任务名>.jsonl` 事件流（`thread.started` 带 `thread_id`，就是会话 id）、`<任务名>.last.md` 最终回复；
  结束时向 `events.log` 追加 `DONE <任务名> HH:MM rc=<n>`。失败时看 `.jsonl` 末尾的 `error` / `turn.failed`。
- 启动方式按 SKILL.md“启动”：长任务用 `launchd-run.sh <标签> <输出目录> env AGENT_DIR=... codex-run.sh ...`。
- 权限：默认 `danger-full-access`（不开沙箱），写路径只能靠任务说明的白名单约束，结果回来时查越界。
  评审、核验类任务加 `CODEX_APPROVE_FOR_ME=1`（`--approve-for-me`，workspace-write 沙箱，越权请求由 Codex 自动审核）。
  `workspace-write` 下 `uv run` 会失败（`~/.cache/uv` 不可写）；要跑 `uv run` 的任务用 `danger-full-access`。
- 手写命令时：`< /dev/null` 必须加（否则等待标准输入）；不在 git 仓库里跑要加 `--skip-git-repo-check`。
- 评审当前改动也可用 `codex exec review`。

## 续作

- `codex exec resume <thread_id> "<意见>"`：同样加 `--json -o`、同样的 `-m`、强度、`model_context_window`、`model_auto_compact_token_limit`。
  `resume` 不接受 `-s`，沙箱用 `-c sandbox_mode='"danger-full-access"'` 传，并先 `cd` 到原工作目录。
  不要用 `--last`：并行时容易取错会话。
- resume 前先确认原进程已退出，否则报 “thread active writer”。
- 同一任务重开新会话（不是 resume）时，先把旧的 `.jsonl`、`.last.md` 改名留档，避免按文件取 `thread_id` 取到旧会话。
- 进程被杀后，用 resume 让同一会话“从中断处继续，先看 git status 确认进度”，说明这是协调者的中断。
- **不要在内置工具调用（尤其是 image_gen）进行中杀掉 Codex。** 2026-11-22，一个生图会话在 image_gen 生成中途被协调者两次停掉。会话记录里留下了没有输出的工具调用（`Custom tool call output is missing for call id`），之后 resume 每次请求都断流（Broken pipe、tls handshake eof、5/5 重连失败），会话只能作废。
  - 中途要追加要求时，先看会话文件最后一条是不是未完成的工具调用；是的话等它返回再停。
  - 或者干脆让这一轮跑完，再续作改正。
  - 已经损坏的会话不要再 resume，新开会话，在任务说明里写明要读哪些交接文件。

## 监控

- 活动信号：`~/.codex/sessions` 里含该 `thread_id` 的会话文件（`ls -t ~/.codex/sessions/*/*/*/*<thread_id>* | head -1`）中
  `token_count` 事件的 `total_tokens` 最后一次增长的时间。**不看文件修改时间**：流挂起时仍每 30 秒写空推理条目；
  `--json` 的 `.jsonl` 在长推理时也不动。10-09 两种都踩过，实际 token 两小时不涨。
- `scripts/wait-events.sh <输出目录>`（`run_in_background: true`）已按 token 增长算空闲分钟数：有 `DONE` 行就返回，
  约 9.5 分钟无事件时返回各会话的空闲分钟数。超过 30 分钟不涨按卡住处理：停掉 launchd 任务，用简短续跑说明
  resume 同一会话（先看 `git status`、小步推进、长分析写文件）。
- 也可以用 `watch-subagent.sh`（见 `monitoring.md`），进程号 `pgrep -f "codex.* exec .*<工作目录>" | head -1`
  （用了 `--profile` 时命令行是 `codex --profile <名> exec ...`，只按 `codex exec` 匹配会漏）。

## 并行数

Codex 进程不占 Claude 的子代理槽位；并行数由用户或调用方的流程定，另受账号限额约束。遇到限额，恢复后 resume 续跑。

## 生图会话不要一直续作（2026-11-22）

内置 image_gen 的每张输入图、输出图都会以图片形式进入会话上下文。一个生图会话做过二三十张之后（会话文件 50MB 以上），续作时每一步要隔 10 分钟左右，25 分钟只出 1 张。所以生图按批次开新会话：一批做完就结束，下一批用新会话，任务说明写成自包含的，不写“规则同前”。停掉旧会话前用会话文件确认没有未完成的 image_gen 调用。

## 别让 Codex 操作用户的桌面（2026-11-23）

Codex 带 computer use（`cua_repl` 工具）。任务说明如果把命令行限制得太死（例如“只允许 ffmpeg”），Codex 读不了文本文件，就会去启动 TextEdit、VS Code 这些图形程序来读，抢占用户正在用的屏幕。所以：
- 只读和审查类任务，要明确放行只读命令（`cat`、`sed -n`、`ls`、`ffprobe`），并写明“看图用自带的 view_image”。
- 说明里加一句：不用 computer use 或 cua，不打开任何图形界面程序。
- 派出 1–2 分钟后检查事件流，`grep -c cua_repl <任务名>.jsonl` 应为 0。不为 0 就停掉，改说明后重派。
- 任务说明文件要传绝对路径。codex-run.sh 读取说明文件时以调用时的当前目录为准，不以 `-C` 指定的工作目录为准。
