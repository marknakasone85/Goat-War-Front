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
# 4. Wi-Fi like the far end of the house (packets late, 5% lost, 2.5 s of nothing): the friend's picture must stay
#    smooth (under 1% of movements go backwards) and the battlefield must not vanish.
# 5. Wi-Fi: a friend who joins after the battle has ended gets the end screen and goes on to the next level.
# 6. Wi-Fi: a wrong JOIN CODE is turned away (a host started with --code=; games have no code otherwise).
# 6c. Wi-Fi: a friend that floods the host with messages is dropped.
# 6b. Wi-Fi: a friend finds the host's game by itself and joins with no code and no address.
# 7. The finale, every phase, to the win.
cd "$(dirname "$0")/.." || exit 1
APP="${1:-builds/next/Goat War Front.app}"; BIN="$APP/Contents/MacOS/Goat War Front"
[ -x "$BIN" ] || { echo "No app at $APP" >&2; exit 1; }
LOG="$(mktemp -d)"; MAX=170
echo "Checking $(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist") (logs: $LOG)"

# The app writes its log in big chunks when it goes to a file; through a terminal (script) it comes line by line.
run() { local log=$1; shift; exec script -q -t 0 "$log" "$BIN" --headless -- "$@" < /dev/null > /dev/null 2>&1; }

# wifi <name> <port> <host test flags> <log to watch: host|friend> <pattern> <times it must appear> [friend flag]
wifi() {
  local n=$1 port=$2 flag=$3 who=$4 pat=$5 times=$6 ff=$7 r="FAILED: timed out" h f i nb="--no-bots" jn="--join=127.0.0.1"
  [ -n "$FIND" ] && jn="--find-test"          # the friend finds the game by itself, like a kid pressing JOIN
  [ -n "$BOTS" ] && nb=""
  run "$LOG/$n.host" --host --port=$port --goatwar --goat-level=0 --autostart=8 --autodeploy \
    $nb --probe --profile=check_h_$n $flag --exit-after=$MAX & h=$!
  sleep ${DELAY:-3}
  run "$LOG/$n.friend" $jn --port=$port --autodeploy --team=1 $nb --probe --profile=check_f_$n $ff \
    --exit-after=$MAX & f=$!
  for ((i = 0; i < MAX; i++)); do
    kill -0 $h 2>/dev/null || { r="FAILED: the host stopped"; break; }
    kill -0 $f 2>/dev/null || { r="FAILED: the friend stopped"; break; }
    if [ "$(grep -c "$pat" "$LOG/$n.$who")" -ge "$times" ] && { [ "$n" = code ] || grep -q "NET registered" "$LOG/$n.host"; }; then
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
  run "$LOG/finale.host" --solo --goat-level=13 --win-test --win-at=5 --finale-test --autodeploy --no-bots --probe \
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

# Three cases at a time (2.1.6): all nine at once were 17 copies of the game on 8 cores. The Mac got so slow that a
# host needed over 20 s to load a battle and friends gave up: failures that had nothing to do with the game.
settle() {          # wait (at most 60 s) until the Mac has room
  local i cores; cores=$(sysctl -n hw.ncpu)
  for ((i = 0; i < 30; i++)); do
    [ "$(sysctl -n vm.loadavg | awk -v c="$cores" '{print ($2 < c * 1.5) ? 1 : 0}')" = 1 ] && return
    sleep 2
  done
  echo "(this Mac is very busy: load $(sysctl -n vm.loadavg)); failures may only mean that)"
}
settle
wifi next 24692 "--win-test --win-at=5 --next-test" friend "lv=pitchfork" 1 2>/dev/null &
wifi lobby 24694 "--win-test --win-at=5 --menu-test" host "^BREAKABLES" 2 2>/dev/null &
DELAY=17 wifi late 24700 "--win-test --win-at=5" friend "lv=pitchfork" 1 2>/dev/null &
wait; settle
wifi code 24702 "--code=4321" friend "Wrong JOIN CODE" 1 --code=1111 2>/dev/null &
# (no broadcasts: only the ask-every-address way, the one that works when a router blocks broadcasts)
FIND=1 wifi find 24704 "--disc-port=24796 --no-bcast" friend "CLIENT t=.*me=mbt" 1 --disc-port=24796 2>/dev/null &
wifi slow 24696 "" friend "CLIENT t=.*me=mbt" 1 --slow-load=12 2>/dev/null &
wait; settle
BOTS=1 wifi rough 24698 "" friend "NETQ" 8 --bad-wifi=90,5,14,2.5 2>/dev/null &
wifi flood 24706 "" host "NET too many messages" 1 --flood-test 2>/dev/null &
finale 2>/dev/null &
wait
bad=0
for n in next lobby slow rough late code find flood finale; do
  r="$(cat "$LOG/$n.result" 2>/dev/null || echo "FAILED: no result")"
  e=$(cat "$LOG/$n".host "$LOG/$n".friend 2>/dev/null | grep -c "SCRIPT ERROR")
  [ "$n" = slow ] && [ "$(grep -c "NET registered" "$LOG/slow.host")" != 1 ] && r="FAILED: the slow friend was dropped"
  if [ "$n" = rough ] && [ "$r" = ok ]; then
    q="$(grep -a NETQ "$LOG/rough.friend" | tail -1)"
    j=$(echo "$q" | sed 's/.*jerks=\([0-9]*\) of \([0-9]*\).*/\1/'); m=$(echo "$q" | sed 's/.*jerks=\([0-9]*\) of \([0-9]*\).*/\2/'); w=$(echo "$q" | sed 's/.*wipes=\([0-9]*\).*/\1/')
    [ "$m" -gt 5000 ] && [ $((j * 100)) -lt "$m" ] && [ "$w" = 0 ] || r="FAILED: jerky or wiped ($q)"
    [ "$r" = ok ] && r="ok   ($j of $m movements went backwards, wiped $w times)"
  fi
  [ "$n" = late ] && [ "$r" = ok ] && ! grep -aq "CLIENT END" "$LOG/late.friend" && r="FAILED: the late friend got no end screen"
  [ "$n" = code ] && [ "$(grep -ac "NET registered" "$LOG/code.host")" != 0 ] && r="FAILED: a wrong code got in"
  [ "$e" -gt 0 ] && r="$r, $e SCRIPT ERRORS"
  printf '%-8s %s\n' "$n" "$r"
  [ "${r:0:2}" = "ok" ] || bad=1
done
[ $bad = 0 ] && echo "ALL GOOD" || echo "DO NOT RELEASE"
exit $bad
