#!/bin/bash
# hook のプロセスは制御端末を持たないことがあり /dev/tty に書けないため、祖先プロセスの pty を探して書く
mode="$1"

# 背景シェルの完了待ちで止まっているときは、ユーザーの操作待ちではないので yellow にせず reset する。
# hook の入力に背景タスクの情報は無いため、transcript の「開始した ID」と「完了通知の task-id」の差で判定する。
if [ "$mode" = yellow ] && [ ! -t 0 ]; then
  tp=$(sed -n 's/.*"transcript_path" *: *"\([^"]*\)".*/\1/p' 2>/dev/null | head -1)
  # /clear 直後のようにまだ Claude の応答が無いセッションでは、idle_prompt でも「作業が止まった」わけではないので yellow にしない
  if [ -n "$tp" ] && [ -r "$tp" ] && ! grep -q '"type":"assistant"' "$tp" 2>/dev/null; then
    mode=reset
  elif [ -n "$tp" ] && [ -r "$tp" ]; then
    started=$(grep -o 'Command running in background with ID: [a-z0-9]*' "$tp" 2>/dev/null | awk '{print $NF}' | sort -u)
    finished=$(grep -o '<task-id>[a-z0-9]*</task-id>[^<]*<tool-use-id>[^<]*</tool-use-id>[^<]*<output-file>[^<]*</output-file>[^<]*<status>\(completed\|failed\|killed\)' "$tp" 2>/dev/null | sed 's/^<task-id>\([a-z0-9]*\)<.*/\1/' | sort -u)
    running=$(comm -23 <(printf '%s\n' "$started") <(printf '%s\n' "$finished") | grep -c .)
    [ "$running" -gt 0 ] && mode=reset
  fi
fi

case "$mode" in
  red)    seq='\033]6;1;bg;red;brightness;255\a\033]6;1;bg;green;brightness;60\a\033]6;1;bg;blue;brightness;60\a\033]11;#4a1010\a' ;;
  yellow|ask) seq='\033]6;1;bg;red;brightness;255\a\033]6;1;bg;green;brightness;190\a\033]6;1;bg;blue;brightness;0\a\033]11;#4a3a00\a' ;;
  reset)  seq='\033]6;1;bg;*;default\a\033]111\a' ;;
  *) exit 0 ;;
esac
target=""
pid=$$
while [ -n "$pid" ] && [ "$pid" -gt 1 ]; do
  for fd in 0 1 2; do
    t=$(readlink "/proc/$pid/fd/$fd" 2>/dev/null || true)
    case "$t" in /dev/pts/*) target=$t; break 2 ;; esac
  done
  pid=$(sed -E 's/^[0-9]+ \(.*\) [A-Z] ([0-9]+) .*/\1/' "/proc/$pid/stat" 2>/dev/null || true)
done
# macOS には /proc が無いので、ps で祖先プロセスの tty を探す
if [ -z "$target" ] && [ ! -d /proc/$$ ]; then
  pid=$$
  while [ -n "$pid" ] && [ "$pid" -gt 1 ]; do
    set -- $(ps -o tty=,ppid= -p "$pid" 2>/dev/null)
    case "$1" in ttys*) target="/dev/$1"; break ;; esac
    pid=$2
  done
fi
if [ -z "$target" ] && ( : > /dev/tty ) 2>/dev/null; then target=/dev/tty; fi
echo "$(date +%T) $mode -> ${target:-none}" >> /tmp/tabcolor-hook.log
if [ -n "$target" ]; then { printf "$seq" > "$target"; } 2>/dev/null || true; fi
exit 0
