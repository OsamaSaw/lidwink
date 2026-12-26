#!/bin/zsh
# Records the README's pictures into docs/images. Needs: brew install webp
set -e
cd "$(dirname "$0")/.."
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/src" docs/images
cp scripts/pictures.swift "$WORK/src/main.swift"; cp scripts/phone.swift "$WORK/src/"
swiftc -Onone -j 8 -D DEBUG -swift-version 5 -module-name Lidwink -target "$(uname -m)-apple-macosx14.0" $(ls src/*.swift | grep -v /main.swift) "$WORK"/src/*.swift -o "$WORK/shoot"
# Mid-afternoon wherever this runs, so the sky in Daylight is blue.
export TZ="Etc/GMT$(date -u +%H | awk '{ h = $1 - 15; if (h > 12) h -= 24; if (h < -14) h += 24; printf "%+d", h }')"
for scene in ${@:-hero classic daylight dial lens cards face ribbon line android-pair android-from-mac android-to-mac stills}; do
  "$WORK/shoot" "$WORK" "$scene"
  if [[ $scene == stills ]]; then
    for f in "$WORK"/*.png; do cwebp -quiet -q 88 "$f" -o "docs/images/tab-${f:t:r}.webp"; done
  else
    # The loop starts on something worth seeing, for readers who only get its first frame.
    case $scene in hero) at=1.7;; ribbon) at=3.9;; line) at=2.75;; android-pair) at=5.6;; android-from-mac) at=7.4;; android-to-mac) at=4.3;; *) at=2.9;; esac
    awk -v at=$at '{ f[NR] = $1; d[NR] = $2; if (!k && t >= at * 1000) k = NR; t += $2 }
      END { for (i = 0; i < NR; i++) { j = (k - 1 + i) % NR + 1; print f[j], d[j] } }' "$WORK/$scene/frames.txt" > "$WORK/order"
    ARGS=(); while read -r f ms; do ARGS+=(-d $ms "$WORK/$scene/$f"); done < "$WORK/order"
    # Frequent whole frames, or traces of the closed island stay behind.
    img2webp -loop 0 -lossy -q 80 -m 4 -kmin 6 -kmax 13 $ARGS -o "docs/images/$scene.webp"
  fi
done
ls -lh docs/images
