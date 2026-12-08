#!/usr/bin/env bash
# 打印一个子代理当前进度的一行摘要，供定时进度汇报用（只读，不改任何东西）。
#
# 用法：progress.sh <工作目录> [额外活动路径...]
#   工作目录      子代理改代码的仓库或 worktree
#   额外活动路径  会话日志文件或目录（Cursor 的 ~/.cursor/chats/<哈希>/<会话id>、Codex 的 .jsonl 输出文件）
# 输出：改动文件数与增删行数、最近一次活动距今分钟数、最近改动的文件；传入 Claude Code 子代理日志（.jsonl）时再附最近一次工具调用
set -u
workdir=$1
shift
changed=$(git -C "$workdir" status --porcelain --untracked-files=all | cut -c4-)
nfiles=$(printf '%s' "$changed" | grep -c . || true)
stat=$(git -C "$workdir" diff --shortstat HEAD 2>/dev/null | sed 's/^ *//')
latest=$({
  for p in "$@"; do
    if [ -d "$p" ]; then find "$p" -type f -exec stat -f %m {} + ; else stat -L -f %m "$p"; fi
  done
  [ "$nfiles" -gt 0 ] && printf '%s\n' "$changed" | sed "s|^|$workdir/|" | tr '\n' '\0' | xargs -0 stat -f %m
} 2>/dev/null | sort -n | tail -1)
idle="?"
[ -n "${latest:-}" ] && idle=$(( ( $(date +%s) - latest ) / 60 ))
newest=""
[ "$nfiles" -gt 0 ] && newest=$(printf '%s\n' "$changed" | sed "s|^|$workdir/|" | tr '\n' '\0' | xargs -0 ls -t 2>/dev/null | head -1)
# Claude Code 子代理的会话日志（.output 是指向 .jsonl 的软链接）：附上它最近一次工具调用，说明正在做什么
doing=""
for p in "$@"; do
  [ -f "$p" ] && doing=$(python3 - "$p" <<'PY' 2>/dev/null
import json, sys
for line in reversed(open(sys.argv[1]).read().splitlines()):
    for c in json.loads(line).get("message", {}).get("content", []):
        if isinstance(c, dict) and c.get("type") == "tool_use":
            i = c["input"]
            print(c["name"], str(i.get("command") or i.get("file_path") or i.get("description") or i)[:100])
            sys.exit()
PY
)
done
echo "$(date +%H:%M) 改动 ${nfiles} 个文件（${stat:-无 diff}）；最近活动 ${idle} 分钟前；最近改动 ${newest:-无}${doing:+；最近一次调用 $doing}"
