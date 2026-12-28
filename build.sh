#!/bin/bash
# Builds the app into build/. Nothing outside this folder is touched.
#   bash build.sh            build/dotMD Reader.app, optimized and signed
#   bash build.sh --updater  the same with the updater of released copies inside. Only dmg.sh and GitHub's test need it.
#   bash build.sh --checks   build/checks/dotMD Reader Checks.app, the same code with Tests/Checks.swift inside
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer MACOSX_DEPLOYMENT_TARGET=14.2; unset SDKROOT
files=(Sources/*.swift); flags=(-O); app="build/dotMD Reader.app"
if [ "${1:-}" = --checks ]; then files+=(Tests/Checks.swift); flags=(-O -D CHECKS); app="build/checks/dotMD Reader Checks.app"; fi
# The build number: the day of the commit in New York and its place in that day, such as 2026122801. It rises with every commit: after 2026122899 comes 2026122899.100.
number() { local days n; days="$(TZ=America/New_York git log --date=format-local:%Y%m%d --format=%cd)"; n="$(grep -c "^$(head -1 <<< "$days")$" <<< "$days")"; if [ "$n" -gt 99 ]; then n="99.$n"; else n="$(printf %02d "$n")"; fi; printf '%s%s' "$(head -1 <<< "$days")" "$n"; }
updater=""; if [ "${1:-}" = --updater ]; then updater=yes; bash updates.sh fetch build/sparkle; flags+=(-D UPDATER -F build/sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks); fi
mkdir -p build/checks; next="build/next-$$.app"; trap 'rm -rf "$next"' EXIT
mkdir -p "$next/Contents/MacOS" "$next/Contents/Resources"
xcrun --sdk macosx swiftc -swift-version 5 -module-name dotMDreader -target arm64-apple-macosx14.2 "${flags[@]}" "${files[@]}" -framework AppKit -framework WebKit -o "$next/Contents/MacOS/dotMD Reader"
cp Resources/Info.plist "$next/Contents/"; cp Resources/dotMDreader.icns "$next/Contents/Resources/" 2>/dev/null || true
rsync -a Web "$next/Contents/Resources/"; rsync -a --exclude fetch.sh --exclude SHA256SUMS Vendor/ "$next/Contents/Resources/Web/vendor/"
p="$next/Contents/Info.plist"
if commit="$(git rev-parse --short HEAD 2>/dev/null)"; then plutil -insert SourceCommit -string "$commit" "$p"; plutil -replace CFBundleVersion -string "$(number)" "$p"; fi
if [ "${1:-}" = --checks ]; then plutil -replace CFBundleIdentifier -string com.rapidcrush.dotmdreader.checks "$p"; plutil -replace CFBundleName -string "dotMD Reader Checks" "$p"; fi
# A copy that somebody builds is never offered a released update.
if [ -z "$updater" ]; then for k in $(plutil -p "$p" | sed -n 's/^  "\(SU[A-Za-z]*\)" =>.*/\1/p'); do plutil -remove "$k" "$p"; done; fi
sign="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: Rapid Crush[^"]*\)".*/\1/p' | head -1)"
stamp=--timestamp; if [ "${1:-}" = --checks ]; then stamp=--timestamp=none; fi
if [ -n "$updater" ]; then [ -n "$sign" ] || stamp=--timestamp=none; bash updates.sh embed build/sparkle "$next" "${sign:--}" "$stamp"; fi
codesign --force --options runtime "$stamp" --sign "${sign:--}" "$next"
if [ -n "$updater" ]; then bash updates.sh signed "$next"; fi
rm -rf "$app"; mv "$next" "$app"; echo "$app"
