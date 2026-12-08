#!/bin/sh
# codex-run.sh <任务名> <工作目录> <强度> <任务说明文件> [模型]
# 默认用 codex login 登录的账号；CODEX_PROFILE=<名> 时加根级 --profile（自定义 model provider，见 references/codex.md）。
# CODEX_BIN 可指定 codex 的绝对路径（PATH 里有多个 codex 时用）。
# 模型默认 gpt-6.1-sol；强度按用户指定，未指定时调用方传 high。
# 上下文窗口：luna 系模型 256k，其它 Codex 模型 512k（-c model_context_window）；可用 CODEX_CONTEXT 覆盖（token 数）。
# CODEX_APPROVE_FOR_ME=1 时用 --approve-for-me（workspace-write 沙箱，越权请求由 Codex 自动审核批准），否则不开沙箱（danger-full-access）。
# 短任务用 Bash run_in_background 启动；预计超过约 20 分钟的用 launchd-run.sh 启动（见 SKILL.md 第 3 节）。输出写到 $AGENT_DIR（默认当前目录）：
#   <任务名>.jsonl 事件流、<任务名>.last.md 最终回复；结束时向 events.log 追加 "DONE <任务名> HH:MM rc=n"。
D=${AGENT_DIR:-$PWD}
PROFILE=""
[ -n "${CODEX_PROFILE:-}" ] && PROFILE="--profile $CODEX_PROFILE"
M=${5:-gpt-6.1-sol}
case "$M" in *luna*) CTX=256000 ;; *) CTX=512000 ;; esac
CTX=${CODEX_CONTEXT:-$CTX}
if [ "${CODEX_APPROVE_FOR_ME:-0}" = 1 ]; then PERM=--approve-for-me; else PERM="-s danger-full-access"; fi
# 工作目录不在 git 仓库里时 codex 直接退出（"Not inside a trusted directory"），自动补 --skip-git-repo-check。
git -C "$2" rev-parse --git-dir >/dev/null 2>&1 || PERM="$PERM --skip-git-repo-check"
# $PROFILE、$PERM 要分词，故不加引号
# shellcheck disable=SC2086
"${CODEX_BIN:-codex}" $PROFILE exec -m "$M" -c model_context_window="$CTX" -c model_auto_compact_token_limit=200000 -c model_reasoning_effort="\"$3\"" -c web_search="\"live\"" $PERM -C "$2" --json \
  -o "$D/$1.last.md" "$(cat "$4")" < /dev/null > "$D/$1.jsonl" 2>&1
RC=$?
echo "DONE $1 $(date +%H:%M) rc=$RC" >> "$D/events.log"
