#!/bin/bash
# An older copy finds a newer one and replaces itself, from end to end: with a throwaway key, a feed on this
# Mac and a bundle ID of its own. Needs the Developer ID, because macOS loads the updater only when both are signed.
#   bash Tests/updates.sh
set -euo pipefail
cd "$(dirname "$0")/.."; root="$PWD"; work="$(cd "$(mktemp -d /private/tmp/dotmd-update-test.XXXXXX)" && pwd -P)"; id=com.rapidcrush.dotmdreader.updatetest; port=18765; server=""
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer; bad=0; say() { if [ "$1" = 0 ]; then echo "PASS updates: $2"; else echo "FAIL updates: $2"; bad=1; fi; }
stop() { for p in $(pgrep -f "$work/.*/Contents/MacOS/dotMD Reader" || true); do kill "$p" 2>/dev/null || true; done; }
trap 'stop; [ -z "$server" ] || kill "$server" 2>/dev/null || true; defaults delete $id >/dev/null 2>&1 || true; rm -r "$work"' EXIT
printf 'import CryptoKit\nfor _ in 0..<2 { let k = Curve25519.Signing.PrivateKey(); print(k.rawRepresentation.base64EncodedString(), k.publicKey.rawRepresentation.base64EncodedString()) }\n' > "$work/key.swift"
(umask 077; xcrun swift "$work/key.swift" > "$work/keys"); public="$(sed -n '1s/.* //p' "$work/keys")"; sed -n '1s/ .*//p' "$work/keys" > "$work/seed"; sed -n '2s/ .*//p' "$work/keys" > "$work/wrong"
make() { # make <folder> <version> <build>
  mkdir "$work/$1"; git ls-files -z --cached --others --exclude-standard | grep -zv '^Pictures/\|^design/' | xargs -0 tar cf - | tar xf - -C "$work/$1"; mkdir -p "$work/$1/build"; cp build/Sparkle-*.tar.xz "$work/$1/build/" 2>/dev/null || true
  ( cd "$work/$1"; p=Resources/Info.plist; for kv in "CFBundleIdentifier=$id" "CFBundleShortVersionString=$2" "CFBundleVersion=$3" "SUPublicEDKey=$public" "SUFeedURL=http://localhost:$port/appcast.xml"; do plutil -replace "${kv%%=*}" -string "${kv#*=}" "$p"; done; plutil -replace NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$p"
    sed -i '' -e 's|^private_key() .*|private_key() { cat "$SEED"; }|' -e '/xcrun stapler validate/d' -e "s|^page=.*|page=http://localhost:$port|" updates.sh; GIT_DIR=/nowhere bash build.sh --updater > build.log 2>&1 || { tail -5 build.log; exit 1; } ); }
make old 1.0.0 100 & make new 9.0.0 900 & wait %1 && wait %2
cd "$work/new"; mkdir -p image dist; ditto "build/dotMD Reader.app" "image/dotMD Reader.app"; hdiutil create -quiet -srcfolder image -volname t -fs HFS+ -format UDZO dist/dotMD-Reader-9.0.0.dmg; printf 'service none\naccount none\n' > names
SEED="$work/wrong" bash updates.sh key names > /dev/null 2>&1 && say 1 "a key that is not the app's is accepted" || say 0 "a key that is not the app's is refused"
SEED="$work/seed" bash updates.sh key names > /dev/null; SEED="$work/seed" bash updates.sh appcast names dist/dotMD-Reader-9.0.0.dmg > appcast.log 2>&1 || { cat appcast.log; exit 1; }
mkdir "$work/web"; cp dist/* "$work/web/"; cat > "$work/serve.ts" <<'T'
const [dir, port, log] = process.argv.slice(2); import { appendFileSync } from "node:fs";
Bun.serve({ port: +port, fetch(r) { const n = new URL(r.url).pathname.split("/").pop()!; appendFileSync(log, `${n} | ${r.headers.get("user-agent")} | cookie ${r.headers.has("cookie") ? "yes" : "no"} | ${new URL(r.url).search ? "more" : "nothing more"}\n`); return new Response(Bun.file(dir + "/" + n)); } });
T
bun "$work/serve.ts" "$work/web" $port "$work/asked" & server=$!; sleep 1
run() { # run <automatic yes|no> <what>: starts the old copy hidden
  stop; defaults delete $id >/dev/null 2>&1 || true; defaults write $id SUAutomaticallyUpdate -bool "$1"; defaults write $id asked -bool true; : > "$work/asked"; mkdir "$work/$2"; ditto "$work/old/build/dotMD Reader.app" "$work/$2/dotMD Reader.app"; open -g -j -n "$work/$2/dotMD Reader.app" --args -ApplePersistenceIgnoreState YES; }
version() { plutil -extract CFBundleShortVersionString raw "$1/dotMD Reader.app/Contents/Info.plist"; }
start="$(date '+%Y-%m-%d %H:%M:%S')"; run no found
for _ in $(seq 40); do /usr/bin/log show --start "$start" --style compact --predicate "subsystem == \"$id\"" 2>/dev/null | grep -q 'update found: 9.0.0' && break; sleep 0.5; done
/usr/bin/log show --start "$start" --style compact --predicate "subsystem == \"$id\"" 2>/dev/null | grep -q 'update found: 9.0.0'; say $? "the daily look finds 9.0.0"
! grep -q dmg "$work/asked"; say $? "nothing is downloaded before the person agrees"
[ "$(sort -u "$work/asked")" = "appcast.xml | dotMD Reader | cookie no | nothing more" ]; say $? "the request says only this: $(sort -u "$work/asked" | tr '\n' ';')"
run yes installed; for _ in $(seq 60); do grep -q dmg "$work/asked" && break; sleep 0.5; done; sleep 4; stop
for _ in $(seq 60); do [ "$(version "$work/installed" 2>/dev/null)" = 9.0.0 ] && break; sleep 0.5; done
v="$(version "$work/installed")"; [ "$v" = 9.0.0 ] && codesign --verify --strict --deep "$work/installed/dotMD Reader.app"; say $? "with automatic installing on, quitting leaves version $v, signature whole"
# One changed byte in the image, and one in the feed.
printf 'x' | dd of="$work/web/dotMD-Reader-9.0.0.dmg" bs=1 seek=5000 conv=notrunc 2>/dev/null; run yes changed; for _ in $(seq 60); do grep -q dmg "$work/asked" && break; sleep 0.5; done; sleep 4; stop; sleep 3
[ "$(version "$work/changed")" = 1.0.0 ]; say $? "a changed image is refused"
cp dist/*.dmg "$work/web/"; sed -i '' 's/9\.0\.0/9.0.1/' "$work/web/appcast.xml"; run yes feed; sleep 8; stop; sleep 2; ! grep -q dmg "$work/asked" && [ "$(version "$work/feed")" = 1.0.0 ]; say $? "a changed feed is refused"
exit $bad
