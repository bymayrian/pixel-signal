#!/bin/bash
# Policy tests for watch-grok-bot.sh. No launchd, no GUI.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP"
# shellcheck disable=SC1091
source "$ROOT/watch-grok-bot.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }

expect_action() {
  local grok="$1" signal="$2" dismissed="$3" want="$4"
  local got
  got="$(decide_action "$grok" "$signal" "$dismissed")"
  [ "$got" = "$want" ] || fail "decide($grok,$signal,$dismissed) = $got, want $want"
}

# User 退出 must not relaunch, even while Grok Bot is still up.
expect_action 1 0 1 noop
expect_action 1 1 1 quit
expect_action 0 0 1 noop
expect_action 0 1 1 quit
# Unchanged lifecycle when the user has not dismissed the light.
expect_action 1 0 0 launch
expect_action 1 1 0 noop
expect_action 0 1 0 quit
expect_action 0 0 0 noop

# Bundle preference: current name wins; legacy name is only a fallback.
new_app="$TMP/Applications/Grok Bot 状态灯.app"
old_app="$TMP/Applications/小梅信号灯.app"
export XIAOMEI_SIGNAL_APP_NEW="$new_app"
export XIAOMEI_SIGNAL_APP_OLD="$old_app"

mkdir -p "$old_app/Contents/MacOS" "$new_app/Contents/MacOS"
printf '#!/bin/sh\nexit 0\n' > "$old_app/Contents/MacOS/XiaomeiSignal"
printf '#!/bin/sh\nexit 0\n' > "$new_app/Contents/MacOS/XiaomeiSignal"
chmod +x "$old_app/Contents/MacOS/XiaomeiSignal" "$new_app/Contents/MacOS/XiaomeiSignal"

got="$(preferred_app)"
[ "$got" = "$new_app" ] || fail "preferred both = $got"

rm -rf "$new_app"
got="$(preferred_app)"
[ "$got" = "$old_app" ] || fail "preferred legacy = $got"

rm -rf "$old_app"
got="$(preferred_app || true)"
[ -z "$got" ] || fail "preferred none should be empty, got $got"

# Dismissed: do not call open, do not leave a watcher token behind.
mkdir -p "$HOME/Library/Application Support/XiaomeiSignal"
printf 'stamp\n' > "$HOME/Library/Application Support/XiaomeiSignal/user-dismissed"
mkdir -p "$TMP/bin"
cat > "$TMP/bin/open" <<'EOF'
#!/bin/sh
echo "OPEN $*" >> "$HOME/open.log"
exit 0
EOF
chmod +x "$TMP/bin/open"
export PATH="$TMP/bin:$PATH"

mkdir -p "$old_app/Contents/MacOS"
printf '#!/bin/sh\nexit 0\n' > "$old_app/Contents/MacOS/XiaomeiSignal"
chmod +x "$old_app/Contents/MacOS/XiaomeiSignal"

launch_signal "$old_app"
[ ! -f "$HOME/open.log" ] || fail "open was called after user dismiss"
[ ! -f "$HOME/Library/Application Support/XiaomeiSignal/launched-by-watcher" ] || fail "watcher token left behind after dismiss"

# Not dismissed: open is called and the token is written first.
rm -f "$HOME/Library/Application Support/XiaomeiSignal/user-dismissed"
launch_signal "$old_app"
[ -f "$HOME/open.log" ] || fail "open was not called"
grep -q "$old_app" "$HOME/open.log" || fail "open args missing app path"
[ -f "$HOME/Library/Application Support/XiaomeiSignal/launched-by-watcher" ] || fail "watcher token missing"
token="$(cat "$HOME/Library/Application Support/XiaomeiSignal/launched-by-watcher")"
case "$token" in
  ''|*[!0-9]*) fail "watcher token should be epoch seconds, got $token" ;;
esac

echo "watch policy ok"
