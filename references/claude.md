# Claude 子代理（Sonnet、Opus）

## 用 Claude Code 内置的 Agent 工具

**子代理是 Claude 模型时，用 Agent 工具派发，不要用 `claude -p`。** Agent 工具的结果回传、完成通知、续作都已接好；
`claude -p` 在桌面 App 里拿不到宿主托管的认证（报 “Not logged in”），还要自己管输出、监控和续作，又和协调者共用额度。

| 用途 | `subagent_type` | 定义 |
|---|---|---|
| 开发（实现、重构、修 bug、测试），默认 | `sonnet-high` | Sonnet 5.5，High effort |
| 用户指定 Sonnet Medium 时（如并行的调研任务） | `sonnet-medium` | Sonnet 5.5，Medium effort |
| 极其复杂的问题（见 SKILL.md“选谁”） | `opus-high` | Opus 5.5，High effort |

- 定义在 `~/.claude/agents/*.md`，写死了 `model` 和 `effort`。**不要再传 `model`**（会覆盖定义）。
  Agent 工具调用时不能指定 effort，所以要固定档位只能靠这些定义。
- 定义只在会话启动时加载。可用列表里没有需要的类型时，告诉用户需要重开会话；不要改用 general-purpose 加 `model` 冒充（effort 不受控）。
- `Explore`、`Plan` 是只读的，不能写代码。
- **等待**：默认后台运行（不传 `run_in_background: false`），完成时自动通知。不用 `watch-subagent.sh`。
  日志在派发结果的 `output_file`（边做边写），可作心跳的活动信号；不要整份读进上下文。
- **worktree**：不要用 `isolation: "worktree"`，它可能从落后的 `origin/main` 建分支（2026-10-02 一轮因此白做）。
  由协调者从 HEAD 手动建，在任务说明里写明路径（见 SKILL.md“并行与 worktree”）。
- **续作**（返工、下一阶段、同类后续任务）：`SendMessage` 发给原子代理（agent ID），它保留已有上下文。
- **汇报**：子代理的最终回复不会直接展示给用户，由我转述要点。
- 子代理收尾时可能报“仍在等待自己的后台任务”，之后会再通知一两次，内容多半只是后台监视器超时，读一眼即可。
- 要求“返工交原代理”的执行任务用 Agent 工具派，不要放进 Workflow 脚本：工作流里的代理不能用 SendMessage 续作。
  用户改模型或返工规则时，先查有没有正在跑的 Workflow，停掉或改脚本再续（2026-10-22 教训）。
- 评测要区分 effort 或精确统计 token 时也会用 `claude -p`，那是 `subagent-benchmark` 的场景。
