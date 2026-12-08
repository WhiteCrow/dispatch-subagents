#!/bin/sh
# wait-events.sh <目录> — 用 Bash run_in_background 运行（不要前台等，避免占住会话；脚本最长约 9.5 分钟）。<目录>/events.log 出现未读的 DONE 行就打印并退出；
# 约 9.5 分钟内没有新事件，则打印 <目录> 下各 *.jsonl 的空闲分钟数后退出（用来发现卡住的子代理）。
N=$1
seen=$(cat "$N/events.seen" 2>/dev/null || echo 0)
for i in $(seq 1 57); do
  n=$(grep -c DONE "$N/events.log" 2>/dev/null || true); n=${n:-0}
  if [ "$n" -gt "$seen" ]; then tail -n $((n-seen)) "$N/events.log"; echo "$n" > "$N/events.seen"; exit 0; fi
  /bin/sleep 10
done
now=$(date +%s)
# 只看顶层的任务日志：子代理工作目录里的 *.jsonl 可能很多、文件名带空格（2026-10-03 实测会让脚本报错退出）
# Codex 的 --json 输出不记推理，长推理时会静止；有 thread_id 时改看 ~/.codex/sessions 里的会话文件
find "$N" -maxdepth 1 \( -name '*.jsonl' -o -name '*.log' \) ! -name events.log -mmin -180 | while IFS= read -r j; do
  a="$j"; t=$(grep -o '"thread_id":"[^"]*"' "$j" 2>/dev/null | head -1 | cut -d'"' -f4)
  s=""; [ -n "$t" ] && s=$(ls -t ~/.codex/sessions/*/*/*/*"$t"* 2>/dev/null | head -1)
  if [ -n "$s" ]; then
    # 挂起的流仍会每 30 秒写空推理条目，文件时间不可信；取 total_tokens 最后一次变化的时间
    m=$(python3 -c 'import sys,json,datetime as D
last=None;ts=None
for l in open(sys.argv[1]):
  if "\"token_count\"" not in l: continue
  d=json.loads(l);i=(d["payload"].get("info") or {}).get("total_token_usage",{}).get("total_tokens")
  if i!=last: last=i;ts=d["timestamp"]
print(int((D.datetime.now(D.timezone.utc)-D.datetime.fromisoformat(ts.replace("Z","+00:00"))).total_seconds()//60) if ts else -1)' "$s")
    echo "$(basename "$j") idle ${m}min (token 增长)"
  else echo "$(basename "$j") idle $(( (now-$(stat -f %m "$a"))/60 ))min"; fi; done
echo "no new events $(date +%H:%M)"
