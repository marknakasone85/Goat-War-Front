#!/bin/bash
# Check an exported Mac app before a release (a minute or two, no window, its own save profiles and ports).
# Only exported builds crash on a missing engine object (the editor just logs it), so always test the app itself.
#
#   tools/check_build.sh                              checks builds/next/Goat War Front.app
#   tools/check_build.sh "/path/Goat War Front.app"   checks that one
#
# 1. Wi-Fi: the host clicks NEXT LEVEL, a friend is connected: both must reach the next battle.
# 2. Wi-Fi: the host clicks Back to the lobby: the host must keep running and start another battle.
# 3. Wi-Fi: the friend's laptop is slow (12 s to load the battle): it must stay connected and deploy.
# 4. The finale, every phase, to the win.
cd "$(dirname "$0")/.." || exit 1
APP="${1:-builds/next/Goat War Front.app}"; BIN="$APP/Contents/MacOS/Goat War Front"
[ -x "$BIN" ] || { echo "No app at $APP" >&2; exit 1; }
LOG="$(mktemp -d)"; MAX=170
echo "Checking $(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist") (logs: $LOG)"

# The app writes its log in big chunks when it goes to a file; through a terminal (script) it comes line by line.
run() { local log=$1; shift; exec script -q -t 0 "$log" "$BIN" --headless -- "$@" < /dev/null > /dev/null 2>&1; }

# wifi <name> <port> <host test flags> <log to watch: host|friend> <pattern> <times it must appear> [friend flag]
wifi() {
  local n=$1 port=$2 flag=$3 who=$4 pat=$5 times=$6 ff=$7 r="FAILED: timed out" h f i
  run "$LOG/$n.host" --host --port=$port --goatwar --goat-level=0 --autostart=8 --autodeploy \
    --no-bots --probe --profile=check_h_$n $flag --exit-after=$MAX & h=$!
  sleep 3
  run "$LOG/$n.friend" --join=127.0.0.1 --port=$port --autodeploy --team=1 --no-bots --probe --profile=check_f_$n $ff \
    --exit-after=$MAX & f=$!
  for ((i = 0; i < MAX; i++)); do
    kill -0 $h 2>/dev/null || { r="FAILED: the host stopped"; break; }
    kill -0 $f 2>/dev/null || { r="FAILED: the friend stopped"; break; }
    if [ "$(grep -c "$pat" "$LOG/$n.$who")" -ge "$times" ] && grep -q "NET registered" "$LOG/$n.host"; then
      sleep 4          # still alive a little later?
      kill -0 $h 2>/dev/null && kill -0 $f 2>/dev/null && r="ok" || r="FAILED: stopped right after"
      break
    fi
    sleep 1
  done
  kill $h $f 2>/dev/null; wait $h $f 2>/dev/null
  echo "$r" > "$LOG/$n.result"
}

finale() {
  local r="FAILED: never got to the win" p i
  run "$LOG/finale.host" --solo --goat-level=12 --win-test --win-at=5 --finale-test --autodeploy --no-bots --probe \
    --profile=check_finale --exit-after=$MAX & p=$!
  for ((i = 0; i < MAX; i++)); do
    kill -0 $p 2>/dev/null || { r="FAILED: stopped"; break; }
    if grep -q "phase=won" "$LOG/finale.host"; then
      sleep 4
      kill -0 $p 2>/dev/null && r="ok" || r="FAILED: stopped right after the win"
      break
    fi
    sleep 1
  done
  kill $p 2>/dev/null; wait $p 2>/dev/null
  echo "$r" > "$LOG/finale.result"
}

wifi next 24692 "--win-test --win-at=5 --next-test" friend "lv=stampede" 1 2>/dev/null &
wifi lobby 24694 "--win-test --win-at=5 --menu-test" host "^BREAKABLES" 2 2>/dev/null &
wifi slow 24696 "" friend "CLIENT t=.*me=mbt" 1 --slow-load=12 2>/dev/null &
finale 2>/dev/null &
wait
bad=0
for n in next lobby slow finale; do
  r="$(cat "$LOG/$n.result" 2>/dev/null || echo "FAILED: no result")"
  e=$(cat "$LOG/$n".host "$LOG/$n".friend 2>/dev/null | grep -c "SCRIPT ERROR")
  [ "$n" = slow ] && [ "$(grep -c "NET registered" "$LOG/slow.host")" != 1 ] && r="FAILED: the slow friend was dropped"
  [ "$e" -gt 0 ] && r="$r, $e SCRIPT ERRORS"
  printf '%-8s %s\n' "$n" "$r"
  [ "$r" = "ok" ] || bad=1
done
[ $bad = 0 ] && echo "ALL GOOD" || echo "DO NOT RELEASE"
exit $bad
