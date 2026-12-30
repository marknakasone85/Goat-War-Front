#!/bin/bash
# Make data/graphics.json: every different kind of surface the game draws, so scripts/menu/get_ready.gd can get them ready
# in the menu after an install (without it the first battle is frozen for most of a minute on a Mac).
# Plays every level and mode for a moment without a window, four at a time (about four minutes on an M3 Air).
# Run it after adding a material, a shader, a model with a new kind of surface, or a level. A surface that isn't in the
# list still works: it's only made ready in the battle, as before.
#
#   tools/make_graphics_list.sh           all of it
#   tools/make_graphics_list.sh --check   say what is missing from the list, change nothing
#   ONLY=intro tools/make_graphics_list.sh --add   play just that one and add what's new to the list
cd "$(dirname "$0")/.." || exit 1
D="$(mktemp -d)"; echo "(lists and logs: $D)"
one() {           # one <name> <game seconds> <flags or scene...>
  local n=$1 s=$2; shift 2
  local scene=(); [ "${1:0:6}" = "res://" ] && { scene=("$1"); shift; }
  perl -e 'alarm 170; exec @ARGV' nice godot --headless --fixed-fps 60 --path . "${scene[@]}" -- "$@" --profile=graphics --list-graphics="$D/$n.json" --exit-after="$s" > "$D/$n.log" 2>&1
  [ -s "$D/$n.json" ] || echo "NOTHING from $n (see $D/$n.log)"
}
export -f one; export D
{
  for i in 0 1 2 3 4 5 6 7 8 9 10 11 12; do echo "goat$i 45 --goat-level=$i --autodeploy --difficulty=hard"; done
  echo "finale 100 --solo --goat-level=13 --win-test --win-at=5 --finale-test --autodeploy"
  for i in 0 1 2 3 4 5; do echo "monster$i 45 --monster=$i --autodeploy"; done
  for i in 0 1 2 3 4 5; do echo "campaign$i 40 --campaign=$i --autodeploy"; done
  for m in dunetown valleytown; do echo "town$m 45 --solo --fight=assault --map=$m --autodeploy"; done
  for q in 0 2; do for m in valley atoll steppe; do echo "quick$m$q 45 --solo --fight=flags --map=$m --autodeploy --quality=$q --vehicle=gunship"; done; done
  echo "boss 45 --goat-level=12 --boss-test --autodeploy"
  echo "laser 45 --solo --laser-test --autodeploy --class=scout --vehicle=none"
  echo "menu 20 --menu"
  echo "ending 30 res://scenes/ending.tscn --menu"
  echo "intro 58 res://scenes/intro.tscn --menu"
  echo "zoo 34 res://scenes/petting_zoo.tscn --menu"
} | grep "^${ONLY:-}" | xargs -P 4 -L 1 bash -c 'one "$@"' _
python3 - "$D" "$1" <<'PY'
import glob, json, sys
d, check = sys.argv[1], sys.argv[2] == "--check"
key = lambda e: json.dumps(e, sort_keys=True)
found = {}
for f in sorted(glob.glob(d + "/*.json")):
    for e in json.load(open(f)):
        found.setdefault(key(e), (e, f.split("/")[-1][:-5]))
mats = []
for k, (e, _) in found.items():
    for m in (e.get("mat"), e.get("process")):
        if m and m not in mats:
            mats.append(m)
print("%d kinds of surface, %d materials" % (len(found), len(mats)))
try:
    have = {key(e) for e in json.load(open("data/graphics.json"))}
except (OSError, ValueError):
    have = set()
new = [k for k in found if k not in have]
for k in new[:40]:
    print("NEW (%s): %s" % (found[k][1], k[:200]))
print("%d of them are not in data/graphics.json yet, %d there were not seen this time" % (len(new), len(have - set(found))))
if check:
    sys.exit(1 if new else 0)
if sys.argv[2] == "--add":
    for e in json.load(open("data/graphics.json")):
        found.setdefault(key(e), (e, ""))
json.dump([found[k][0] for k in sorted(found)], open("data/graphics.json", "w"), indent=0, sort_keys=True)
print("wrote data/graphics.json")
PY
