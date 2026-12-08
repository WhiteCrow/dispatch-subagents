#!/usr/bin/env bash
# 进度汇报用的心跳：等 N 秒后输出一行进度摘要并退出（退出即唤醒协调者，协调者汇报后重新启动）。
#
# 用法：heartbeat.sh <间隔秒> <工作目录> [额外活动路径...]    （用 Bash run_in_background 启动，不要前台等）
#   工作目录、额外活动路径含义同 progress.sh
# 环境变量：
#   HEARTBEAT_UNTIL  截止时间（epoch 秒）；到点后输出 EXPIRED 并退出，用来实现 24 小时上限
# 子代理完成后，对仍在等待中的心跳任务用 TaskStop 停掉，不要让它再唤醒一次。
set -u
interval=$1 workdir=$2
shift 2
sleep "$interval"
if [ -n "${HEARTBEAT_UNTIL:-}" ] && [ "$(date +%s)" -gt "$HEARTBEAT_UNTIL" ]; then
  echo "EXPIRED $(date +%H:%M) 已超过汇报截止时间，停止汇报"
  exit 0
fi
"$(dirname "$0")/progress.sh" "$workdir" "$@"
