# dispatch-subagents

一个 Claude Code Skill：让 Claude Code 作为协调者，把任务派给子代理去做，并管好整个过程。子代理可以是 Claude（Sonnet、Opus），也可以是别家模型的命令行工具：Codex CLI（GPT）、Cursor CLI（Grok、Composer）、Antigravity CLI（Gemini）。

它规定了：
- 选哪个模型、用哪个工具派发；
- 怎么把任务分给子代理，同类任务尽量交给同一个会话续作，省上下文和 token；
- 怎么在后台启动；长任务用一次性 launchd 任务，Claude Code 重启也不会把它杀掉；
- 怎么写任务说明；
- 怎么监控、发现卡住、续作和返工；
- 并行时怎么分 Git worktree。

## 目录

```
SKILL.md            主文件，Claude Code 读这个
references/         各通道的细节（claude / codex / cursor / agy）和监控方法
scripts/            启动、等待、心跳、卡住检测脚本
agents/             三个子代理定义（sonnet-high、sonnet-medium、opus-high）
```

## 安装

```bash
git clone <本仓库> ~/.claude/skills/dispatch-subagents
mkdir -p ~/.claude/agents
cp ~/.claude/skills/dispatch-subagents/agents/*.md ~/.claude/agents/
chmod +x ~/.claude/skills/dispatch-subagents/scripts/*.sh
```

子代理定义只在会话启动时加载，装好后要重开 Claude Code 会话。

## 环境要求

- **macOS**：脚本用了 `launchctl`、`stat -f`、`md5 -qs`，在 Linux 上不能直接用。
- Claude Code。
- 按需安装（只用 Claude 子代理时都不需要）：
  - [Codex CLI](https://github.com/openai/codex)，先 `codex login`
  - Cursor CLI（`cursor-agent`），先登录
  - Antigravity CLI（`agy`），先登录

## 使用前请注意

- **权限全开**：Codex 默认用 `danger-full-access`，agy 用 `--dangerously-skip-permissions`。这些模式下子代理可以执行任意命令、写任意文件，只能靠任务说明里的白名单约束。请在你信任的仓库和机器上使用，并检查子代理的改动。
- **模型名会过时**：文中的模型名和档位（如 `gpt-6.1-sol`、`grok-4.7`、`gemini-3.8-flash-high`、Sonnet / Opus 5.5）是写这份 Skill 时的版本，请按你能用的模型修改 `SKILL.md`、`references/` 和 `agents/`。
- **提到但没有包含的 Skill**：文中提到的 `implement-spec`、`subagent-benchmark` 是作者的其他 Skill，不在本仓库里，没有也不影响本 Skill 使用。
- `references/cursor.md` 里有一个可选的本地补丁：改 Cursor CLI 安装目录里的保活超时，只在经本地代理连接、遇到超时报错时才需要。
- 文中保留了一些日期，如“（2026-10-02 出过）”。它们记录的是某条规则因为哪次实际故障而加上的。

## 许可

MIT，见 [LICENSE](LICENSE)。
