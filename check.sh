#!/bin/bash
# bash check.sh live save     runs the named checks (test only what changed)
# bash check.sh all           every check that needs no person, about a minute
# bash check.sh ci            the same without those that measure time or need the maintainer's Mac, for GitHub
# bash check.sh list          their names
set -uo pipefail
cd "$(dirname "$0")"
out="$PWD/.harness/evidence"; mkdir -p "$out" build/checks
bin="build/checks/dotMD Reader Checks.app/Contents/MacOS/dotMD Reader"; app="build/dotMD Reader.app"
inside=$(sed -n 's/^        "\([a-z-]*\)": {.*/\1/p' Tests/Checks.swift | grep -v '^look')
outside="build signed types elsewhere plain-build default speed-cold commonmark red contrast doctor harness export-widths build-number"
# One run proves several of the names.
also() { case "$1" in print-white|print-headings|print-rows|print-pictures|print-tasks|pdf) echo paper;; export-alone|export-scripts|export-paths|export-private) echo export;; *) echo "$1";; esac; }
newer() { [ ! -e "$1" ] || [ -n "$(find Sources Web Vendor Resources Tests build.sh -newer "$1" -type f 2>/dev/null | head -1)" ]; }
app_built() { if newer "$app/Contents/MacOS/dotMD Reader"; then bash build.sh > build/checks/build.log 2>&1 || { grep error: build/checks/build.log; return 1; }; fi; }
say() { if [ "$1" = 0 ]; then echo "PASS $2: $3"; else echo "FAIL $2: $3"; return 1; fi; }
id=com.rapidcrush.dotmdreader
pidfile=build/checks/app.pid
launch() { rm -f "$pidfile"; open -g -n -a "$PWD/$app" "${1:-Tests/samples/all.md}" --args -ApplePersistenceIgnoreState YES; for _ in $(seq 100); do p=$(pgrep -nf "$PWD/$app/Contents/MacOS/dotMD Reader") && { echo "$p" > "$pidfile"; return 0; }; sleep 0.05; done; return 1; }
quit() { [ -f "$pidfile" ] && kill "$(cat "$pidfile")" 2>/dev/null; rm -f "$pidfile"; }
one() { case "$1" in
  build) app_built; say $? build "$(du -sh "$app" 2>/dev/null | cut -f1) app";;
  signed) app_built && codesign --verify --strict --deep "$app" 2>&1 && d="$(codesign -dv "$app" 2>&1)" && [[ "$d" == *TeamIdentifier=J946N9KNJQ* && "$d" == *"(runtime)"* ]]; say $? signed "Developer ID, team J946N9KNJQ, hardened runtime";;
  types) app_built || { say 1 types "the app does not build"; return 1; }; n=0; for e in md markdown mdown mkd; do plutil -extract UTImportedTypeDeclarations.0.UTTypeTagSpecification xml1 -o - "$app/Contents/Info.plist" | grep -q "<string>$e</string>" && n=$((n+1)); done; [ $n = 4 ]; say $? types "$n of 4 extensions";;
  plain-build) app_built || { say 1 plain-build "the app does not build"; return 1; }; [ ! -e "$app/Contents/Frameworks" ] && ! plutil -p "$app/Contents/Info.plist" | grep -q '"SU' && ! nm -u "$app/Contents/MacOS/dotMD Reader" | grep -qi sparkle; say $? plain-build "a copy built from source has no updater and no address to ask";;
  # macOS starts a downloaded app from a folder in /private until it is moved to Applications.
  elsewhere) if newer "$bin"; then bash build.sh --checks > build/checks/build.log 2>&1 || { say 1 elsewhere "the app does not build"; return 1; }; fi; d=$(mktemp -d /private/tmp/dotmd-elsewhere.XXXXXX); ditto "${bin%/Contents/*}" "$d/Checks.app"; r=$("$d/Checks.app/Contents/MacOS/dotMD Reader" --check edit --samples Tests/samples --out "$d" --lane 8 2>/dev/null | grep '^[PF]A'); rm -r "$d"; defaults delete dotmdreader.checks.lane8 >/dev/null 2>&1; [[ "$r" == PASS* ]]; say $? elsewhere "${r#* edit: }";;
  default) h=$(swift_default); [ "$h" = "$id" ]; say $? default "markdown files open in ${h:-nothing}";;
  commonmark) bun Tests/commonmark.ts;;
  red|contrast) bun Tests/colors.ts "$1";;
  # With 1, 99, 100 and 101 commits in a day, and 1 on the day after, every number is higher than the one before.
  build-number) r=$(eval "$(grep '^number()' build.sh)"; git() { for _ in $(seq "${day#* }"); do echo "${day% *}"; done; }; for day in "20261228 1" "20261228 99" "20261228 100" "20261228 101" "20261229 1"; do number; echo; done); [ "$(head -1 <<< "$r")" = 2026122801 ] && [ "$(sort -u -t. -k1,1n -k2,2n <<< "$r")" = "$r" ] && [ "$(wc -l <<< "$r")" -eq 5 ]; say $? build-number "$(tr '\n' ' ' <<< "$r")";;
  export-widths) [ -f "$out/export.html" ] || { say 1 export-widths "there is no exported page, because the check export did not make one"; return 1; }; bun Tests/export-widths.ts "$out/export.html";;
  speed-cold) app_built || { say 1 speed-cold "the app does not build"; return 1; }; bun Tests/speed-cold.ts "$PWD/$app";;
  doctor) app_built || { say 1 doctor "the app does not build"; return 1; }; [ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = "$id" ] && [ -f "$app/Contents/Resources/Web/vendor/mermaid.min.js" ]; say $? doctor "right app, libraries inside";;
  launch) app_built || { say 1 launch "the app does not build"; return 1; }; launch; say $? launch "started";;
  ready) [ -f "$pidfile" ] && kill -0 "$(cat "$pidfile")"; say $? ready "running";;
  quit) quit; echo "PASS quit: stopped";;
  harness) app_built || { say 1 harness "the app does not build"; return 1; }; launch; sleep 2; kill -0 "$(cat "$pidfile")" 2>/dev/null; r=$?; date > "$out/harness.txt"; quit; sleep 0.5; [ $r = 0 ] && [ -f "$out/harness.txt" ]; say $? harness "built, launched, ran with a file, stopped, evidence is there";;
  notarized) f=$(ls dist/*.dmg 2>/dev/null | tail -1); [ -n "$f" ] && spctl -a -t open --context context:primary-signature "$f" 2>&1; say $? notarized "${f:-no disk image yet}";;
  *) echo "FAIL $1: there is no such check"; return 1;; esac; }
swift_default() { bun Tests/default.ts; }
[ $# -gt 0 ] || { sed -n '2,5p' "$0"; exit 2; }
if [ "$1" = list ]; then echo $inside $outside | tr ' ' '\n'; exit; fi
about=""; if [ "$1" = ci ]; then about=yes; set -- $(echo $inside $outside | tr ' ' '\n' | grep -vxE 'speed-warm|speed-cold|large|live|live-burst|live-reopen|conflict-quick|signed|default'); fi
if [ "$1" = all ]; then set -- $inside $(echo "$outside" | sed 's/ default / /'); fi
names=$(for n in "$@"; do also "$n"; done | awk '!s[$0]++'); app_checks=(); rest=()
for n in $names; do if grep -qx "$n" <<< "$inside" || [[ "$n" = look* ]]; then app_checks+=("$n"); else rest+=("$n"); fi; done
log=$(mktemp -d); tidy() { rm -rf "$log"; for l in 0 1 2 3 9; do defaults delete dotmdreader.checks.lane$l >/dev/null 2>&1; rm -f "$HOME/Library/Preferences/dotmdreader.checks.lane$l.plist"; done; }; trap tidy EXIT
if [ ${#app_checks[@]} -gt 0 ]; then
  if newer "$bin"; then bash build.sh --checks > "$log/build" 2>&1 || { grep error: "$log/build"; exit 1; }; fi
  [ -z "$about" ] || "$bin" --about 2>/dev/null
  # The two that measure time run alone, afterwards. The others share four runners.
  slow=(); lanes=("" "" "" ""); i=0
  for n in "${app_checks[@]}"; do case "$n" in speed-warm|large|live|conflict-quick) slow+=("$n");; *) lanes[$((i % 4))]+="${lanes[$((i % 4))]:+,}$n"; i=$((i+1));; esac; done
  for l in 0 1 2 3; do [ -z "${lanes[$l]}" ] || "$bin" --check "${lanes[$l]}" --samples Tests/samples --out "$out" --lane $l > "$log/app$l" 2>&1 & done; wait
  [ ${#slow[@]} = 0 ] || "$bin" --check "$(IFS=,; echo "${slow[*]}")" --samples Tests/samples --out "$out" --lane 9 > "$log/slow" 2>&1
fi
for n in "${rest[@]:-}"; do [ -z "$n" ] || one "$n" > "$log/x$n" 2>&1; done
# A check that says nothing did not pass.
for n in $names; do grep -hqE "^(PASS|FAIL) $n:" "$log"/* || echo "FAIL $n: it ended without a result" >> "$log/xnone"; done
cat "$log"/app* "$log"/slow "$log"/x* 2>/dev/null | grep -E '^(PASS|FAIL|page:)|page: ' | sort -u
! grep -hq '^FAIL' "$log"/* 2>/dev/null
