#!/bin/bash
# Show the pixel light while Grok Bot is running; hide it when Grok Bot quits.
# A user 退出 writes ~/Library/Application Support/XiaomeiSignal/user-dismissed
# (see XiaomeiSignal.swift). While that file exists, do not open the light again.
SUPPORT="$HOME/Library/Application Support/XiaomeiSignal"
LOG="$SUPPORT/watch.log"
DISMISS="$SUPPORT/user-dismissed"
WATCHER_TOKEN="$SUPPORT/launched-by-watcher"

# Only the main app process — a Helper can linger after quit and must not count as the light.
is_grok_running() {
  pgrep -f "/Applications/Grok Bot.app/Contents/MacOS/Grok Bot" >/dev/null 2>&1 && return 0
  pgrep -x "Grok Bot" >/dev/null 2>&1 && return 0
  return 1
}

is_signal_running() {
  pgrep -x XiaomeiSignal >/dev/null 2>&1
}

user_dismissed() {
  [ -f "$DISMISS" ]
}

# Prefer the current bundle name; fall back to the pre-rename bundle if that is all that is installed.
preferred_app() {
  local new_app="${XIAOMEI_SIGNAL_APP_NEW:-$HOME/Applications/Grok Bot 状态灯.app}"
  local old_app="${XIAOMEI_SIGNAL_APP_OLD:-$HOME/Applications/小梅信号灯.app}"
  if [ -x "$new_app/Contents/MacOS/XiaomeiSignal" ]; then
    printf '%s\n' "$new_app"
  elif [ -x "$old_app/Contents/MacOS/XiaomeiSignal" ]; then
    printf '%s\n' "$old_app"
  fi
}

quit_signal() {
  pkill -x XiaomeiSignal 2>/dev/null || true
}

launch_signal() {
  local app="$1"
  local bin="$app/Contents/MacOS/XiaomeiSignal"
  if user_dismissed; then
    return 0
  fi
  mkdir -p "$SUPPORT"
  date +%s > "$WATCHER_TOKEN"
  # Quit can land while the token is written. Drop the token and do not open.
  if user_dismissed; then
    rm -f "$WATCHER_TOKEN"
    return 0
  fi
  if [ ! -x "$bin" ]; then
    rm -f "$WATCHER_TOKEN"
    return 0
  fi
  # `open` detaches the app from this launchd job. The CLI flag + token tell the app
  # this start was ours, so a quit that raced the open is still honored.
  if open "$app" --args --launched-by-watcher >/dev/null 2>&1; then
    return 0
  fi
  XIAOMEI_SIGNAL_LAUNCHED_BY_WATCHER=1 "$bin" >/dev/null 2>&1 &
}

# grok_running, signal_running, dismissed are 1 or 0.
# Prints launch, quit, or noop. Kept separate so the policy can be tested.
decide_action() {
  local grok="$1" signal="$2" dismissed="$3"
  if [ "$dismissed" = "1" ]; then
    if [ "$signal" = "1" ]; then
      printf '%s\n' quit
    else
      printf '%s\n' noop
    fi
    return 0
  fi
  if [ "$grok" = "1" ]; then
    if [ "$signal" = "1" ]; then
      printf '%s\n' noop
    else
      printf '%s\n' launch
    fi
    return 0
  fi
  if [ "$signal" = "1" ]; then
    printf '%s\n' quit
  else
    printf '%s\n' noop
  fi
}

run_watch_loop() {
  mkdir -p "$SUPPORT"
  echo "$(date '+%F %T') watcher start" >> "$LOG"
  while true; do
    local grok=0 signal=0 dismissed=0 action app
    if is_grok_running; then grok=1; fi
    if is_signal_running; then signal=1; fi
    if user_dismissed; then dismissed=1; fi
    action="$(decide_action "$grok" "$signal" "$dismissed")"
    case "$action" in
      launch)
        app="$(preferred_app)"
        if [ -n "$app" ]; then
          echo "$(date '+%F %T') Grok Bot up -> open signal" >> "$LOG"
          launch_signal "$app"
        fi
        ;;
      quit)
        if [ "$dismissed" = "1" ]; then
          echo "$(date '+%F %T') user dismissed -> quit signal" >> "$LOG"
        else
          echo "$(date '+%F %T') Grok Bot down -> quit signal" >> "$LOG"
        fi
        quit_signal
        ;;
    esac
    sleep 5
  done
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  run_watch_loop
fi
