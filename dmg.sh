#!/bin/bash
# Makes dist/dotMD-Reader-<version>.dmg from a clean, committed tree.
#   bash dmg.sh                        signed, for this Mac
#   NOTARY_KEY=<file> bash dmg.sh      also sent to Apple for notarization, so that it opens on any Mac.
#                                      The file names the Keychain entry of the App Store Connect API key, with three
#                                      lines: "service", "key" (its ID) and "issuer". It holds no secret.
#   UPDATE_KEY=<file> besides          the copy updates itself, and dist/appcast.xml goes into the release beside the image.
#                                      The first lines of updates.sh say what is in that file.
set -euo pipefail
cd "$(dirname "$0")"; export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer; unset SDKROOT
[ -z "$(git status --porcelain)" ] || { echo "Commit first: the disk image is made from what is committed." >&2; exit 1; }
updater=""; if [ -n "${UPDATE_KEY:-}" ]; then updater=--updater; bash updates.sh key "$UPDATE_KEY"; else echo "No UPDATE_KEY: this copy will not update itself."; fi
bash build.sh $updater; app="build/dotMD Reader.app"; v="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"; out="dist/dotMD-Reader-$v.dmg"
[ ! -e "$out" ] || { echo "$out exists already. Raise the version in Resources/Info.plist, or delete the file yourself." >&2; exit 1; }
sign="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: Rapid Crush[^"]*\)".*/\1/p' | head -1)"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT; mkdir -p dist "$work/f"; ditto "$app" "$work/f/dotMD Reader.app"; ln -s /Applications "$work/f/Applications"
login=()
if [ -n "${NOTARY_KEY:-}" ]; then
  setting() { sed -n "s/^$1  *//p" "$NOTARY_KEY" | head -1 | tr -d '[:space:]'; }
  key="$(setting key)"; service="$(setting service)"; issuer="$(setting issuer)"; [ -n "$key" ] && [ -n "$service" ] && [ -n "$issuer" ] || { echo "$NOTARY_KEY lacks service, key or issuer." >&2; exit 1; }
  # The key goes from the Keychain into a file only this script can read, never to the screen or into a command. It is gone at the end.
  ( umask 077; mkdir "$work/login"; { echo "-----BEGIN PRIVATE"" KEY-----"; security find-generic-password -s "$service" -a "$key" -w 2>/dev/null | fold -w 64; echo; echo "-----END PRIVATE"" KEY-----"; } | grep . > "$work/login/key.p8" )
  openssl pkey -in "$work/login/key.p8" -noout >/dev/null 2>&1 || { echo "The Keychain has no usable key for the entry that $NOTARY_KEY names." >&2; exit 1; }
  login=(--key "$work/login/key.p8" --key-id "$key" --issuer "$issuer")
fi
send() { xcrun notarytool submit "$1" "${login[@]}" --wait | grep -E "^ *(id|status):" | sort -u | tee "$work/log"; grep -q "status: Accepted" "$work/log"; }
if [ ${#login[@]} -gt 0 ]; then ditto -c -k --keepParent "$work/f/dotMD Reader.app" "$work/a.zip"; send "$work/a.zip"; xcrun stapler staple "$work/f/dotMD Reader.app"; fi
# The window: the background, the icons in their places, no toolbar. The Finder does it, so the screen must be unlocked.
mkdir "$work/f/.background"; xcrun swift Resources/dmg-background.swift "$work/f/.background/page.tiff"; chmod -R go+rX "$work/f"
hdiutil create -quiet -volname "dotMD Reader $v" -srcfolder "$work/f" -fs HFS+ -format UDRW "$work/rw.dmg"
mount="$(hdiutil attach "$work/rw.dmg" -readwrite -noverify -noautoopen 2>/dev/null | sed -n 's/.*\(\/Volumes\/.*\)$/\1/p' | head -1)"; trap '[ -z "$mount" ] || hdiutil detach "$mount" -quiet -force || true; rm -rf "$work"' EXIT
for _ in $(seq 20); do [ "$(osascript -e 'on run a' -e 'tell application "Finder" to exists disk (item 1 of a)' -e 'end run' "$(basename "$mount")")" = true ] && break; sleep 0.5; done
osascript - "$(basename "$mount")" > /dev/null <<'A'
on run argv
  tell application "Finder"
    tell disk (item 1 of argv)
      open
      set w to container window
      set current view of w to icon view
      set toolbar visible of w to false
      set statusbar visible of w to false
      try
        set pathbar visible of w to false
      end try
      set bounds of w to {300, 200, 900, 600}
      set o to icon view options of w
      set arrangement of o to not arranged
      set icon size of o to 128
      set text size of o to 13
      set label position of o to bottom
      set shows item info of o to false
      set background picture of o to file ".background:page.tiff"
      set position of item "dotMD Reader.app" to {150, 190}
      set position of item "Applications" to {450, 190}
      repeat with hiddenName in {".background", ".fseventsd", ".DS_Store", ".Trashes"}
        try
          set position of item (hiddenName as text) to {300, 1200}
        end try
      end repeat
      update without registering applications
      delay 1
      close
    end tell
  end tell
end run
A
sync; for _ in $(seq 20); do [ -s "$mount/.DS_Store" ] && break; sleep 0.5; done; [ -s "$mount/.DS_Store" ] || { echo "The Finder did not save the window's layout. Is the screen unlocked?" >&2; exit 1; }
hdiutil detach "$mount" -quiet; mount=""
hdiutil convert "$work/rw.dmg" -quiet -format UDZO -imagekey zlib-level=9 -o "$work/out.dmg"; codesign --sign "$sign" --timestamp "$work/out.dmg"
if [ ${#login[@]} -gt 0 ]; then send "$work/out.dmg"; xcrun stapler staple "$work/out.dmg"; fi
mv "$work/out.dmg" "$out"; echo "$out"
if [ -n "$updater" ] && [ ${#login[@]} -gt 0 ]; then bash updates.sh appcast "$UPDATE_KEY" "$out"; fi
