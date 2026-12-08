#!/bin/sh
# launchd-run.sh <标签> <输出目录> <命令...>
# 把一条命令作为一次性 launchd 任务启动，进程完全脱离 Claude Code 的进程树，重启 App 也不会被杀。
# 用于命令行子代理（codex-run.sh、agy-run.sh、cursor-agent）和长时间运行的协调脚本。
#   - 写 <输出目录>/<标签>.plist 和 <标签>.run.sh；任务的 stdout/stderr 进 <标签>.launchd.out/.err。
#   - 命令结束后向 <输出目录>/events.log 追加 "DONE <标签> HH:MM rc=<n>"，再 bootout 自己。
#   - PATH 已含 nvm 的 node 目录（nvm 装的 codex 等命令要靠它，缺了会秒退）。
#   - 同名标签还在运行时拒绝启动（退出码 3）。
# 例：launchd-run.sh codex-review "$S/codex" env AGENT_DIR="$S/codex" \
#       ~/.claude/skills/dispatch-subagents/scripts/codex-run.sh review <工作目录> xhigh "$S/codex/brief.md"
# 限制：launchd 任务里系统自带命令（/bin/ls、/usr/bin/rsync）读写外置盘（/Volumes/...）会报 "Operation not permitted"；
#   项目的 Python（uv 管理的解释器）读写都可以（2026-10-23 实测）。用系统命令拷外置盘的任务改在 Bash 后台跑或改用 Python。
# 暂停批量任务用闸门文件，不要对 launchd 任务的 shell 发 SIGSTOP（子进程退出时整个任务会丢）。
set -e
[ $# -ge 3 ] || { echo "usage: launchd-run.sh <标签> <输出目录> <命令...>" >&2; exit 2; }
TAG=$1; OUT=$2; shift 2
LABEL="local.claude-subagent.$TAG"
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
if launchctl list | awk '{print $3}' | grep -qx "$LABEL"; then
  echo "launchd-run.sh: $LABEL 仍在运行" >&2; exit 3
fi
NODE_BIN=$(ls -d "$HOME"/.nvm/versions/node/*/bin 2>/dev/null | sort -V | tail -1)
RUN="$OUT/$TAG.run.sh"
{
  echo '#!/bin/sh'
  echo "export HOME='$HOME'"
  echo "export PATH='$NODE_BIN:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin'"
  echo "cd '$PWD'"
  for a in "$@"; do printf "'%s' " "$(printf '%s' "$a" | sed "s/'/'\\\\''/g")"; done
  echo
  echo 'RC=$?'
  echo "echo \"DONE $TAG \$(date +%H:%M) rc=\$RC\" >> '$OUT/events.log'"
  echo "launchctl bootout gui/\$(id -u)/$LABEL"
} > "$RUN"
chmod +x "$RUN"
PLIST="$OUT/$TAG.plist"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array><string>/bin/sh</string><string>$RUN</string></array>
<key>RunAtLoad</key><true/><key>KeepAlive</key><false/>
<key>StandardOutPath</key><string>$OUT/$TAG.launchd.out</string>
<key>StandardErrorPath</key><string>$OUT/$TAG.launchd.err</string>
</dict></plist>
EOF
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "started $LABEL"
