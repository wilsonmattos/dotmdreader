#!/bin/bash
# Downloads the libraries the page uses, at fixed versions, and checks them against SHA256SUMS.
# bash Vendor/fetch.sh          fetch and check
# bash Vendor/fetch.sh --pin    fetch and write SHA256SUMS anew (after changing a version here)
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p fonts licenses
trouble="$(mktemp)"; trap 'rm -f "$trouble"' EXIT
get() { curl -sSf --retry 2 -o "$1" "https://cdn.jsdelivr.net/npm/$2" || echo "$2" >> "$trouble"; }
get markdown-it.min.js markdown-it@15.2.1/dist/browser/markdown-it.umd.min.js &
get footnote.min.js markdown-it-footnote@4.1.0/dist/markdown-it-footnote.min.js &
get tasks.min.js markdown-it-task-lists@2.1.1/dist/markdown-it-task-lists.min.js &
get purify.min.js dompurify@3.5.2/dist/purify.min.js &
get highlight.min.js @highlightjs/cdn-assets@11.13.0/highlight.min.js &
get katex.min.js katex@0.19.2/dist/katex.min.js &
get katex.min.css katex@0.19.2/dist/katex.min.css &
get mermaid.min.js mermaid@13.0.0/dist/mermaid.min.js &
for l in markdown-it@15.2.1 markdown-it-footnote@4.1.0 markdown-it-task-lists@2.1.1 dompurify@3.5.2 @highlightjs/cdn-assets@11.13.0 katex@0.19.2 mermaid@13.0.0; do
  n="${l#@}"; get "licenses/${n//\//-}.txt" "$l/LICENSE" &
done
for f in AMS-Regular Caligraphic-Bold Caligraphic-Regular Fraktur-Bold Fraktur-Regular Main-Bold Main-BoldItalic Main-Italic Main-Regular Math-BoldItalic Math-Italic SansSerif-Bold SansSerif-Italic SansSerif-Regular Script-Regular Size1-Regular Size2-Regular Size3-Regular Size4-Regular Typewriter-Regular; do
  get "fonts/KaTeX_$f.woff2" "katex@0.19.2/dist/fonts/KaTeX_$f.woff2" &
done
wait; [ ! -s "$trouble" ] || { echo "These could not be downloaded:" >&2; cat "$trouble" >&2; exit 1; }
if [ "${1:-}" = --pin ]; then find . -type f ! -name SHA256SUMS ! -name fetch.sh | sort | xargs shasum -a 256 > SHA256SUMS; else shasum -a 256 -c SHA256SUMS --quiet; fi
echo "libraries are in place"
