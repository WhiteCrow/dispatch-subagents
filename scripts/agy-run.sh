#!/bin/sh
# agy-run.sh <任务名> <工作目录> <任务说明文件> [模型]
# 用 Antigravity CLI（agy）跑一轮子代理任务，权限全开（--dangerously-skip-permissions）。
# 模型默认 gemini-3.8-flash-high：-high 就是该模型的最高推理档，不能再传 --effort（会报 conflicts）。
# 续作：设 AGY_CONVERSATION=<conversation_id> 即在同一会话里发下一轮（任务说明文件写返工意见）；
#   每一轮用不同的任务名（如 foo、foo-r2），旧轮的输出留档。
# 输出写到 $AGY_DIR（默认当前目录）：
#   <任务名>.json  最终结果（conversation_id、status、response、usage），<任务名>.err  stderr，
#   <任务名>.log   agy 运行日志（边做边写，心跳 / watch-subagent.sh 用作活动信号）。
# 结束时向 events.log 追加 "DONE <任务名> HH:MM rc=n status=<SUCCESS|ERROR|...> cid=<conversation_id>"。
# 用 Bash run_in_background 启动；预计超过约 20 分钟的用 launchd-run.sh 启动（见 SKILL.md 第 3 节）。
D=${AGY_DIR:-$PWD}
NAME=$1 TASK=$3 MODEL=${4:-gemini-3.8-flash-high}
cd "$2" || exit 2
RESUME=""
[ -n "${AGY_CONVERSATION:-}" ] && RESUME="--conversation $AGY_CONVERSATION"
# -p 会把紧跟的参数当 prompt，所以放最后；< /dev/null 防止等待标准输入；$RESUME 要分词，故不加引号
# shellcheck disable=SC2086
agy --model "$MODEL" --dangerously-skip-permissions --output-format json --log-file "$D/$NAME.log" $RESUME \
  -p "$(cat "$TASK")" < /dev/null > "$D/$NAME.json" 2> "$D/$NAME.err"
RC=$?
INFO=$(python3 - "$D/$NAME.json" "${AGY_CONVERSATION:-}" <<'PY' 2>/dev/null
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    print("status=NOJSON cid="); sys.exit()
cid, want = d.get("conversation_id", ""), sys.argv[2]
note = " LOST-SESSION(请求续作 %s，实际是新会话)" % want if want and cid != want else ""
print("status=%s cid=%s%s" % (d.get("status"), cid, note))
PY
)
echo "DONE $NAME $(date +%H:%M) rc=$RC ${INFO:-status=? cid=}" >> "$D/events.log"
