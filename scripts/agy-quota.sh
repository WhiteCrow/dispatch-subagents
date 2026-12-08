#!/bin/sh
# agy-quota.sh [组] — 派发 agy 任务前查剩余额度（agy -p "/usage"，不调用模型、不耗额度）。
# 组：gemini（默认，Gemini Flash / Pro）或 3p（Claude 和 GPT 模型）。同一组里的模型共用额度。
# 输出每个窗口的剩余百分比和重置时间（本地时区）。
# 5 小时窗口剩余低于 $AGY_QUOTA_MIN_5H（默认 5，单位 %），或每周窗口剩余低于 $AGY_QUOTA_MIN_WEEKLY（默认 1）时，
# 最后输出 LOW 并以退出码 3 结束：协调者不要再派新任务，告诉用户重置时间，由用户决定等待还是换模型。查不到时退出码 2。
G=${1:-gemini}
cd /tmp || exit 2
agy --output-format json -p "/usage" < /dev/null 2>/dev/null | python3 -c '
import json, sys
from datetime import datetime
group = sys.argv[1]
limits = {"5h": float(sys.argv[2]), "weekly": float(sys.argv[3])}
try:
    groups = json.load(sys.stdin)["command"]["data"]["groups"]
except Exception:
    print("QUOTA-UNKNOWN 查不到额度（未登录或 agy 报错）"); sys.exit(2)
low = []
for b in (b for g in groups for b in g["buckets"] if b["id"].startswith(group)):
    pct = b["remaining_fraction"] * 100
    reset = datetime.fromisoformat(b["reset_time"].replace("Z", "+00:00")).astimezone()
    print("%-14s 剩余 %5.1f%%  重置 %s" % (b["id"], pct, reset.strftime("%m-%d %H:%M")))
    if pct < limits[b["window"]]:
        low.append("%s 低于 %g%%" % (b["id"], limits[b["window"]]))
if low:
    print("LOW %s，先不要派新任务" % "；".join(low))
    sys.exit(3)
' "$G" "${AGY_QUOTA_MIN_5H:-5}" "${AGY_QUOTA_MIN_WEEKLY:-1}"
