#!/usr/bin/env bash
# 监视一个外部编程子代理，只在出事时输出一行并退出，平时不产生任何输出（省 token）。
#
# 用法：watch-subagent.sh <pid> <工作目录> <检查间隔分钟> <判卡住的静止分钟> [额外活动路径...]
#   pid          子代理 CLI 进程号（Cursor：pgrep -f -- "--workspace <工作目录>"；Codex：pgrep -f "codex.* exec .*<工作目录>"）
#   工作目录      子代理改代码的仓库或 worktree；其中 git 有改动的文件算作活动信号
#   额外活动路径  会话日志文件或目录，例如 Cursor 的 ~/.cursor/chats/<哈希>/<会话id>、
#                Codex 的 ~/.codex/sessions 下当前会话的 jsonl；目录取其中最新文件的修改时间
# 环境变量：
#   WATCH_CMD_LIMIT_MIN  测试 / 检查命令最长可以跑多少分钟仍算“在干活”，默认 30
#   WATCH_UNIT_SEC       “分钟”换算成多少秒，默认 60；只在测试脚本本身时设成 1，让间隔和阈值按秒算
#
# 退出时的输出（恰好一行）：
#   ENDED    进程已退出                         → 去读输出文件验收（或断线则 --resume）
#   STALLED  静止 N 分钟，没有在跑的测试或检查命令 → 由协调者判断：再等、续跑还是停掉
#   STALLED  静止 N 分钟，某个命令跑了超过上限     → 输出里写明是哪个命令、跑了多久
set -u
pid=$1 workdir=$2 interval=$3 idle_limit=$4
shift 4
cmd_limit=${WATCH_CMD_LIMIT_MIN:-30}
unit=${WATCH_UNIT_SEC:-60}
started=$(date +%s)  # 没有任何活动信号时，以开始监视的时间为基准

latest_activity() {
  {
    for p in "$@"; do
      if [ -d "$p" ]; then find "$p" -type f -exec stat -f %m {} + ; else stat -f %m "$p"; fi
    done
    git -C "$workdir" status --porcelain --untracked-files=all \
      | cut -c4- | sed "s|^|$workdir/|" | tr '\n' '\0' | xargs -0 stat -f %m
  } 2>/dev/null | sort -n | tail -1
}

# 子代理下面正在跑的测试 / 检查命令。跑这类命令时日志也会静止，不能据此判卡住；
# 但同一个命令跑得超过上限，本身就是卡住的迹象。只认测试和检查命令（按命令本身判断，见 is_check）：常驻的
# python / node 进程（MCP 服务等）一直都在，不能算“在干活”。
# 输出：有命令在上限内 → "BUSY"；都超过上限 → "OVER <已跑分钟> <命令>"；没有 → 空。
running_checks() {
  ps -A -o pid=,ppid=,etime=,command= | awk -v root="$pid" -v limit="$cmd_limit" '
    function seconds(etime,   days, parts, n) {
      days = 0
      if (split(etime, parts, "-") == 2) { days = parts[1]; etime = parts[2] }
      n = split(etime, parts, ":")
      return days * 86400 + (n == 3 ? parts[1] * 3600 + parts[2] * 60 + parts[3] : parts[1] * 60 + parts[2])
    }
    # 只看命令本身（前两三个词），不看整条命令行：Codex 等把任务说明当参数传入，说明里提到 pytest 不算在跑测试。
    function is_check(c,   w, first) {
      split(c, w, " "); first = w[1]; sub(/.*\//, "", first)
      if (first ~ /^(pytest|ruff)$/) return 1
      if (first ~ /^python[0-9.]*$/ && w[2] == "-m" && w[3] ~ /^(pytest|ruff)$/) return 1
      return (first == "uv" && w[2] == "run") || (first == "npm" && w[2] == "test") \
        || (first == "cargo" && w[2] == "test") || (first == "go" && w[2] == "test")
    }
    {
      p = $1; parent[p] = $2; age[p] = seconds($3)
      $1 = $2 = $3 = ""; sub(/^ +/, ""); cmd[p] = $0
    }
    END {
      oldest = -1
      for (p in parent) {
        if (p == root || !is_check(cmd[p])) continue
        q = p
        while (q in parent && q != root && q != 1) q = parent[q]
        if (q != root) continue
        if (age[p] <= limit * 60) { print "BUSY"; exit }
        if (age[p] > oldest) { oldest = age[p]; slow = cmd[p] }
      }
      if (oldest >= 0) printf "OVER %d %s\n", oldest / 60, substr(slow, 1, 160)
    }'
}

while kill -0 "$pid" 2>/dev/null; do
  sleep $(( interval * unit ))
  kill -0 "$pid" 2>/dev/null || break
  last=$(latest_activity "$@")
  [ "${last:-0}" -gt "$started" ] || last=$started
  idle=$(( ( $(date +%s) - $last ) / unit ))
  [ "$idle" -ge "$idle_limit" ] || continue
  checks=$(running_checks)
  case "$checks" in
    BUSY) ;;
    OVER*)
      read -r _ minutes command <<<"$checks"
      echo "STALLED $(date +%H:%M) 已静止 ${idle} 分钟，命令已运行 ${minutes} 分钟，超过上限 ${cmd_limit} 分钟：${command}（pid ${pid}）"
      exit 0 ;;
    *)
      echo "STALLED $(date +%H:%M) 已静止 ${idle} 分钟，没有在跑的测试或检查命令（pid ${pid}）"
      exit 0 ;;
  esac
done
echo "ENDED $(date +%H:%M) 子代理进程 ${pid} 已退出"
