#!/bin/bash
# Plays RuneUI's base and its working tree through the same walks and says where they differ: what is drawn, what of
# the game is changed, and what is saved. Then it prints the frame budget of both. Takes under three minutes on four
# cores, and 12 walks in place of 60 about one.
#
# Usage: compare.sh <plugin dir> [base ref, main] [random walks, 60]
#
# Some walks start from settings saved by the last release and by the base, so an upgrade that loses one shows. A
# refactor differs in nothing but nesting. For any other change, trace each difference to it: see what one step drew,
# changed and saved in each version, and diff the two, with
#   compare.sh dump <folder the last line gives> <walk> <step>
set -euo pipefail
export WALK_HERE; WALK_HERE=$(cd "$(dirname "$0")" && pwd)

# play <version> <walk>: one walk, named sweep, budget, new, which only saves what a new player starts with, a seed, or
# saved-<name>.
play() {
  cd "$work/src/$1"
  case "$2" in
    sweep) export WALK_MODE=sweep ;;
    budget) export WALK_MODE=budget WALK_DB="$work/saved/base-new.lua" ;;
    new) export WALK_MODE=random WALK_STEPS=0 ;;
    saved-*) export WALK_MODE=random WALK_SEED=2 WALK_STEPS=25 WALK_DB="$work/saved/${2#saved-}.lua" ;;
    *) export WALK_MODE=random WALK_SEED=$2 WALK_STEPS=80 ;;
  esac
  timeout 60 lua5.4 "$WALK_HERE/../fake_client.lua" . "$WALK_HERE/walk.lua" > "$work/$1/$2.txt" 2>&1 ||
    echo "ERROR the walk stopped" >> "$work/$1/$2.txt"
}
export -f play; export work

if [[ "$1" == dump ]]; then
  work=$2
  for version in base new; do
    WALK_DUMP=$((10#$4)) WALK_OUT="$work/$version/$3" play "$version" "$3"
  done
  diff "$work"/{base,new}/"$3.$((10#$4)).txt" | cut -c1-240
  exit 0
fi

plugin=$(cd "$1" && pwd); base=${2:-main}; walks=${3:-60}
work=$(mktemp -d "${TMPDIR:-/tmp}/runeui-walk.XXXXXX")
mkdir -p "$work"/{base,new,saved,src/base,src/new}
jobs=$(getconf _NPROCESSORS_ONLN); jobs=$((jobs > 1 ? jobs - 1 : 1))
git -C "$plugin" archive "$base" | tar -x -C "$work/src/base"
# A copy, so that an edit during the run changes nothing.
tar -c -C "$plugin" main.lua plugin.json src | tar -x -C "$work/src/new"

release=$(git -C "$plugin" describe --tags --abbrev=0 "$base" 2>/dev/null || true)
if [[ -n "$release" ]]; then
  mkdir -p "$work"/{release,src/release}
  git -C "$plugin" archive "$release" | tar -x -C "$work/src/release"
fi
for version in ${release:+release} base; do
  for seed in 3 7 11 new; do echo "$version $seed"; done
done | xargs -P "$jobs" -L 1 bash -c 'WALK_SAVE="$work/saved/$0-$1.lua" play "$0" "$1"'

{
  echo sweep
  seq 1 "$walks"
  for f in "$work"/saved/*.lua; do echo "saved-$(basename "$f" .lua)"; done
} | sed 's/.*/base &\nnew &/' | xargs -P "$jobs" -L 1 bash -c 'play "$0" "$1"'

cd "$work/new"
steps() { grep -hE '^[0-9]+\|' "$@" || true; }
echo "walks: $(ls ./*.txt | wc -l | tr -d ' ')  steps: $(steps ./*.txt | wc -l | tr -d ' ')  saved by: ${release:-no release}, $base"
opened() { echo "$(grep -cE '^[0-9]+\|page ' "$1") pages and $(grep -cE '^[0-9]+\|[^|]+ > ' "$1") tabs"; }
echo "opened by the sweep: $(opened ../base/sweep.txt) of the base, $(opened sweep.txt) of the new"
echo "errors:"
{ grep -hE '^ERROR' ./*.txt || true; } | sort | uniq -c | sort -rn | cut -c1-200 | head -20
echo "steady ticks that write more than the base's, in walks that match it so far:"
for f in *.txt; do
  paste -d '#' <(grep -E '^[0-9]+\||^STEADY' "../base/$f") <(grep -E '^[0-9]+\||^STEADY' "$f") |
    awk -F'#' -v walk="${f%.txt}" '
      function writes(line,   n, i, t) { n = split(line, t, /[ \/]/); w = 0
        for (i = 1; i < n; i++) if (t[i] ~ /^(tick|draw|logic|frame|late)$/) w += t[i + 1]; return w }
      $1 !~ /^STEADY/ { if ($1 != $2) exit; next }
      writes($2) > writes($1) { print "  " walk ": " $2 }' || true
done | head
echo "left after shutdown:"
{ grep -hE 'not destroyed|left on|left changed|WARNING' ./*.txt || true; } | { grep -vE ': 0( |$)' || true; } | sort | uniq -c | sort -rn | head
callbacks() { sed -n 's/^before PluginShutdown: \([0-9]*\) callbacks.*/\1/p' "$1"; }
echo "callbacks on destroyed components that still hold something after the sweep: $(callbacks ../base/sweep.txt) of the base, $(callbacks sweep.txt) of the new"
echo "what differs, by the walks it differs in and the first step of the first:"
for f in *.txt; do
  paste -d '#' <(steps "../base/$f") <(steps "$f") | awk -F'#' -v walk="${f%.txt}" '
    { n = split($1, a, "|"); split($2, b, "|")
      for (i = 4; i < n; i++) { split(a[i], name, " "); if (a[i] != b[i] && !(name[1] in seen)) {
        seen[name[1]] = 1; print name[1] "#" walk ", step " a[1] ", " a[2] } }
      if (a[n] != b[n] && !("order" in seen)) { seen["order"] = 1; print "order#" walk ", step " a[1] ", " a[2] } }'
done | awk -F'#' -v walks="$(ls ./*.txt | wc -l | tr -d ' ')" '
  { count[$1]++; if (!($1 in first)) first[$1] = $2 }
  END {
    says["paint"] = "drawn on the screen"; says["game"] = "changed in the game"; says["db"] = "saved"
    says["draw"] = "nesting of components"; says["order"] = "stacking order"
    for (i = split("paint game db draw order", keys, " "); i > 0; i--) order[i] = keys[i]
    for (i = 1; i <= 5; i++) { k = order[i]
      printf "  %-24s %d of %d walks%s\n", says[k], count[k], walks, k in first ? ", first in " first[k] : "" } }'
for version in base new; do
  play "$version" budget
  sed -n "s/^BUDGET/budget $version/p" "$work/$version/budget.txt"
done
echo "$work"
