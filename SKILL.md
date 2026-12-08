---
name: dispatch-subagents
description: 任何要派子代理的动作都用本 Skill，不论任务是实现、调查、研究、评审还是核验，也不论是哪个流程（如 implement-spec）要派。它规定怎么选模型与通道（Sonnet、Opus 用 Claude Code 内置的 Agent 工具，不用 claude -p；Grok 用 Cursor CLI；GPT 用 Codex CLI；Gemini 用 Antigravity CLI agy）、怎么把任务分给子代理（同类任务尽量交给同一个子代理以节约上下文和 token）、怎么启动（一律后台，长任务用一次性 launchd 任务，派出后不阻塞当前会话）、怎么写任务说明、怎么监控和处理卡住、怎么续作同一会话、并行时怎么分 worktree。当用户要求“让 sonnet / opus / cursor / grok / codex / gemini / agy 去做”“派子代理去做”“用别家模型当 subagent”，或某个流程要派子代理时，务必使用本 Skill。任务怎么拆、做到什么算完、结果怎么验收和合并，由调用它的流程定，不在本 Skill。要比较多个模型的效果或统计 token 消耗，用 subagent-benchmark。
---

# 派发子代理

本文写的 `scripts/`、`references/` 都在本 Skill 目录下（`~/.claude/skills/dispatch-subagents/`），不在项目仓库里；
调用脚本时写绝对路径，否则在仓库目录下会报 `no such file`（2026-10-13 出过）。

## 1. 选谁、用什么通道

**用哪家模型、哪个档位，以用户最近一次的说法为准**（项目记忆里通常有一条“子代理选用”记录当前分工）。用户没说过的新情况，问一句再派。

| 子代理是 | 用什么派发 | 细节 |
|---|---|---|
| Sonnet、Opus（Claude） | Claude Code 内置的 Agent 工具，`subagent_type` 选 `sonnet-high` / `sonnet-medium` / `opus-high`。**不要**用 `claude -p` | `references/claude.md` |
| GPT 系（Codex） | Codex CLI（`codex exec`，经 `scripts/codex-run.sh`）；默认用已登录的账号，自定义 provider 见细节 | `references/codex.md` |
| Grok、Composer | Cursor CLI（`cursor-agent`），配置固定在 `~/.cursor/cli-config.json`，调用时不传 `--model` | `references/cursor.md` |
| Gemini 系 | Antigravity CLI（`agy`，经 `scripts/agy-run.sh`），默认 `gemini-3.8-flash-high` | `references/agy.md` |

**极其复杂的问题派 `opus-high`**（Opus 5.5、High effort），满足一条即可：根因不明、跨多个模块、一轮调查后仍定位不到；
正确性很微妙（并发、缓存一致性、因果性与未来数据、数值精度、状态机），错了不容易被测试发现；改动牵动架构、难以回退；
默认子代理在同一任务上返工两轮仍没做好。普通的实现、重构、修 bug 不算；拿不准时先按普通任务派，返工两轮不过再升级。

## 2. 怎么把任务分给子代理（节约上下文和 token）

子代理每开一个新会话，都要重新读一遍项目规则、相关代码和背景，这部分是重复花费。所以：

- **串行的同类任务，尽量交给同一个子代理**：一个做完，用续作（`SendMessage` / `resume`）把下一个交给它，
  不为每个任务新开一个。例如一串同类的修复、同一批卡的写作、同一模块的连续改动。
- **可以并行的任务，按问题的类别分组**：同类问题交给同一个或同一批子代理，不要把同一类问题拆散给互不相干的多个子代理，
  也不要让一个子代理同时揣着几类不相干的问题。分组时同时考虑写入的文件：两个子代理不改同一批文件。
- **返工一律交回原子代理**，它保留做过的上下文。
- **例外**：
  - 需要独立视角的任务不复用作者的会话：评审、核验交给另一个子代理，研究卡的判定与解读不续写卡的会话。
  - 会话上下文已经很大（接近窗口、频繁压缩）时，下一批交给新会话，并在任务说明里附上前一个会话的要点或交接文件。
- 派发前先看一眼：有没有正在跑或刚做完的子代理，手上就是同类任务的上下文？有就续作它，不新开。

## 3. 启动：一律后台，派出后不阻塞当前会话

- Agent 工具：默认后台（不传 `run_in_background: false`），完成时自动通知。
- 命令行子代理（Codex、Cursor、agy）和长时间运行的协调脚本：
  - 预计 20 分钟以内：Bash 的 `run_in_background: true`，结束即通知。
  - 更长的：用一次性 launchd 任务启动，进程完全脱离 Claude Code，App 重启也不会被杀。
    `nohup … &` 和 Bash 后台任务都会随 App 一起被杀（2026-10-02、10-04 都出过）。

    ```bash
    ~/.claude/skills/dispatch-subagents/scripts/launchd-run.sh <标签> <输出目录> <命令...>
    ```

    脚本写好 plist（PATH 含 nvm 的 node 目录）、启动、结束时向 `<输出目录>/events.log` 追加 `DONE <标签> HH:MM rc=<n>` 并自行退出。
    完成不会自动通知我：紧接着用 `run_in_background: true` 跑 `scripts/wait-events.sh <输出目录>` 等 `DONE` 行。
    launchd 任务里，系统自带的命令（`/bin/ls`、`/usr/bin/rsync` 等）读写外置盘会被 macOS 隐私权限拒绝（“Operation not permitted”）；
    项目的 Python（uv 管理的解释器）实测读写都可以（2026-10-23）。用系统命令拷外置盘的任务改在 Bash 后台跑，或改用 Python 复制。
- **不在前台等**：不用前台 `sleep`、前台轮询循环、前台 `wait-events.sh`；需要等事件的脚本同样后台跑，返回时会唤醒我。
- 派发后马上在下面三条里选一条：有能并行做的事就直接做（不碰子代理在改的文件）；没有就和用户讨论待定的事；
  都没有就一两句话说清派出了什么、预计多久，然后结束本轮，等通知唤醒。
- 通知到达时，我在和用户讨论就在自然的断点处理，不打断当前话题；用户插话时优先回应用户。

## 4. 监控与进度

- **结果靠回调**：子代理一做完就处理，不等下一次检查。
- **每 20 分钟检查一次**（`scripts/heartbeat.sh`，后台跑；用户另有要求按用户的）：看有无卡住或原地打转，
  卡住、打转就自己处理（停掉、在同一会话续作并给出具体纠正意见），不等用户。检查无异常时不打扰用户；用户问进度就给具体时间和数字。
- 命令行子代理另开 `scripts/watch-subagent.sh` 或 `wait-events.sh` 检测卡住。Codex 的活动信号是会话文件里 `total_tokens` 的增长，
  不是文件修改时间。
- 子代理报“在等 X”时，一个检查周期内确认 X 的输出真在出现。东西意外死掉时立即查原因，不报“原因不明”。
- 细节（心跳参数、卡住判定、批量流水线）见 `references/monitoring.md`。

## 5. 任务说明怎么写

子代理没有我的对话上下文。已经写在文件里的信息（规格、票、研究笔记、之前的提交）给路径或编号，不复述；
只在对话里定下、还没落进文件的，写进说明。要做什么、做到什么算完、交回什么，由调用本 Skill 的流程定。

和通道、运行环境有关的固定写法：

1. **工作目录与写入范围**：写明 worktree 路径（见第 6 节）。权限全开的通道（Codex 的 `danger-full-access`、agy）不限制写路径，只能靠说明里的白名单约束；结果回来时查有没有写到白名单外。
2. **进程卫生**（机器上同时跑着别的任务时必写）：
   - 不用 `pkill -f`、`killall` 按模式杀进程，只杀 `pgrep -fl` 确认过的自己的进程号；
     2026-10-07 一个子代理 `pkill -f chain.sh` 连带杀了协调者的 `plan-chain.sh`。
   - 不用 `setsid`：macOS 没有，命令会静默失败。
   - 不删任何锁文件或锁目录，不碰别人的 launchd 任务和 worktree。
3. **不要求前台跑单独的 `sleep`**：Bash 工具会拦截（"Blocked: standalone sleep"），子代理会因此停下。
   需要等待时写 `python3 -c "import time; time.sleep(N)"`，或跑真实的长命令。
4. **等待循环不许用 `pgrep -f "<命令原文>"` 判断进程是否结束**：循环自己的命令行就含这串文字，永远等不完（10-14 空等 40 分钟）。
   改用完成通知、进程号（`wait <pid>` / `kill -0 <pid>`），或在前台跑并设足够的 timeout。
5. **测试和检查的输出写进日志文件**：`<命令> > <日志> 2>&1; echo rc=$? > <日志>.rc`，不经管道（管道会吞掉退出码），日志放协调者的 scratchpad。
   验收时，程序跑出的结果（通过数、失败清单、退出码）直接采信，不重跑；只有子代理自己的主观说法才要核验。
   要核对的是日志晚于最后一次代码改动；之后又改过代码的，只补跑受影响的那几组（重跑已跑过的测试是重复劳动）。
6. **Codex 的长命令在同一条命令里跑完**：Codex 一条命令结束时，会结束它启动的后台子进程。“后台启动、另起一条命令等结果”会把任务半路杀掉（2026-10-24 两个 `sweep plan` 拿到重计算锁后被这样杀掉，子代理还以为在跑）。前台跑也不保险：会话本身中断（服务端报 at capacity）时，挂在下面的命令同样被结束。长的重计算命令让子代理用一次性 launchd 任务启动（包一层 `launchd-run.sh`，输出写日志、退出码写 `.rc`），再单独等 `.rc`。
7. **吸取过的教训写进来源**：同一类问题第二次出现时，除了修这一次，还要把防范写进任务说明模板、本 Skill 或协调脚本，让后来的子代理不再犯。

## 6. 并行与 worktree

- 同时派多个会写文件的子代理时，每个一个 Git worktree，由协调者从 HEAD 手动建：
  `git worktree add -b <分支> <仓库同级目录>/<任务名> HEAD`，在其中装好依赖，任务说明里写明路径。
  不用 Agent 工具的 `isolation: "worktree"`：它可能从落后的 `origin/main` 建分支（2026-10-02 一轮因此白做）。
- 主工作区最多同时只有一个子代理；项目要求不在主工作区改文件时，一律用 worktree。
- 两个子代理不改同一批文件；会冲突的任务排成先后，后一个从前一个合并后的 HEAD 开始。

## 7. 续作与返工

| 通道 | 怎么续作同一会话 |
|---|---|
| Agent 工具 | `SendMessage` 发给原子代理的 agent ID |
| Codex | `codex exec resume <thread_id> "<意见>"`，参数和沙箱写法见 `references/codex.md` |
| Cursor | `cursor-agent ... --resume=<session_id> "<意见>"` |
| agy | `AGY_CONVERSATION=<conversation_id> agy-run.sh <新任务名> ...`，注意 `LOST-SESSION` |

- 续作前确认原进程已退出（同一会话两个进程同时写会出错）；把旧输出改名留档。
- 返工意见只写违反的条目和证据。被协调者中断后续跑时，说明这是协调者的中断，让它先看 `git status` 再继续。

## 本 Skill 不管什么

- 任务怎么拆、做到什么程度算完、结果怎么验收、谁来提交与合并：由调用本 Skill 的流程定（例如 implement-spec 的任务图和 code-review）。
- 比较不同模型的质量、耗时、费用：用 `subagent-benchmark`，它在本 Skill 之上叠加评测专用的配置、计量和监控。
- 没有 Claude Code 的 Cursor / Codex 插件（2026-10-02 已卸载）：一律直接调命令行。
