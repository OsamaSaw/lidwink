#!/bin/zsh
# Records the README's pictures into docs/images. Needs: brew install webp
set -e
cd "$(dirname "$0")/.."
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/src" docs/images
cp scripts/pictures.swift "$WORK/src/main.swift"
swiftc -Onone -j 8 -D DEBUG -swift-version 5 -module-name Lidwink -target "$(uname -m)-apple-macosx14.0" $(ls src/*.swift | grep -v /main.swift) "$WORK/src/main.swift" -o "$WORK/shoot"
# Mid-afternoon wherever this runs, so the sky in Daylight is blue.
export TZ="Etc/GMT$(date -u +%H | awk '{ h = $1 - 15; if (h > 12) h -= 24; if (h < -14) h += 24; printf "%+d", h }')"
for scene in ${@:-hero classic daylight dial lens cards face ribbon line stills}; do
  "$WORK/shoot" "$WORK" "$scene"
  if [[ $scene == stills ]]; then
    for f in "$WORK"/*.png; do cwebp -quiet -q 88 "$f" -o "docs/images/tab-${f:t:r}.webp"; done
  else
    ARGS=(); while read -r f ms; do ARGS+=(-d $ms "$WORK/$scene/$f"); done < "$WORK/$scene/frames.txt"
    img2webp -loop 0 -lossy -q 72 -m 4 $ARGS -o "docs/images/$scene.webp"
  fi
done
ls -lh docs/images
