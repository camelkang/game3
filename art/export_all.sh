#!/bin/sh
# art/src 의 모든 .aseprite 를 art/export 로 내보낸다 (맥, 리눅스).
# Aseprite 경로가 다르면 아래 한 줄만 고친다.
ASEPRITE="${ASEPRITE:-/Applications/Aseprite.app/Contents/MacOS/aseprite}"
cd "$(dirname "$0")" || exit 1
for f in src/*.aseprite; do
  name=$(basename "$f" .aseprite)
  "$ASEPRITE" -b "$f" --sheet-type horizontal --list-tags --format json-array \
    --sheet "export/$name.png" --data "export/$name.json" || exit 1
  echo "내보냄: $name"
done
