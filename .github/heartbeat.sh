#!/bin/bash
# Runs a command and prints a heartbeat (elapsed time + busiest processes) every N seconds, so a slow
# or stuck CI step shows what it is doing instead of going silent. The command's exit code is passed through.
#   .github/heartbeat.sh [-i seconds] command [args...]
set -u
interval=30
if [ "${1:-}" = "-i" ]; then interval=$2; shift 2; fi
start=$(date +%s)
next=$interval
"$@" &
pid=$!
# Background jobs ignore SIGINT in a script, so a cancelled step is forwarded to the command explicitly.
trap 'kill -TERM "$pid" 2>/dev/null' INT TERM
while kill -0 "$pid" 2>/dev/null; do
  sleep 1
  elapsed=$(( $(date +%s) - start ))
  if [ "$elapsed" -ge "$next" ] && kill -0 "$pid" 2>/dev/null; then
    busiest=$(LC_ALL=C ps -axo %cpu=,rss=,comm= | sort -rn | head -3 | awk '{
      cpu = $1; rss = $2; sub(/^ *[0-9.]+ +[0-9]+ +/, ""); n = split($0, path, "/")
      printf "%s%s %s%% %dMB", (NR > 1 ? ", " : ""), path[n], cpu, rss / 1024 }')
    echo "[heartbeat] ${elapsed}s, busiest: ${busiest}"
    next=$(( elapsed + interval ))
  fi
done
wait "$pid"
rc=$?
echo "[heartbeat] finished in $(( $(date +%s) - start ))s, exit code $rc"
exit "$rc"
