#!/bin/sh
set -eu
cd "$(dirname "$0")"
version=$(ruby -rjson -e "puts JSON.parse(File.read('manifest.json')).fetch('version')")
out="../tmp/olli-chrome-$version.zip"
mkdir -p ../tmp
rm -f "$out"
zip -Xq "$out" manifest.json background.js lib/parsers.js content-scripts/collector.js \
  popup/index.html popup/popup.js icons/icon-16.png icons/icon-48.png icons/icon-128.png
unzip -tq "$out"
printf '%s\n' "Created tmp/olli-chrome-$version.zip"
