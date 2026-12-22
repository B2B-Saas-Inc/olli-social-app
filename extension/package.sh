#!/bin/sh
set -eu
cd "$(dirname "$0")"

# The popup's styles and font come from the design system the app vendors
# (spec 15.6). Refresh the copies so the extension stays bundler-free.
design=../vendor/olli-social-design
cp "$design/tokens/dist/tokens.css" popup/tokens.css
cp "$design/fonts/files/Inter-Variable.woff2" "$design/fonts/files/Inter-Variable-LatinExt.woff2" fonts/
cp "$design/fonts/licenses/inter-OFL.txt" fonts/inter-OFL.txt

version=$(ruby -rjson -e "puts JSON.parse(File.read('manifest.json')).fetch('version')")
out="../tmp/olli-chrome-$version.zip"
mkdir -p ../tmp
rm -f "$out"
zip -Xq "$out" manifest.json background.js lib/parsers.js lib/clip.js lib/reddit.js content-scripts/collector.js \
  popup/index.html popup/popup.js popup/reddit.js popup/popup.css popup/tokens.css \
  fonts/Inter-Variable.woff2 fonts/Inter-Variable-LatinExt.woff2 fonts/inter-OFL.txt \
  icons/icon-16.png icons/icon-32.png icons/icon-48.png icons/icon-128.png icons/olli-mark.svg
unzip -tq "$out"
printf '%s\n' "Created tmp/olli-chrome-$version.zip"
