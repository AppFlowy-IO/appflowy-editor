#!/usr/bin/env bash
# Record Flutter widget test checkpoints without capturing the user's desktop.
set -euo pipefail
cd "$(dirname "$0")/.."

case "$(uname -s)" in
  Darwin) os=macos ;;
  Linux) os=linux ;;
  *) echo "Run on Linux or macOS." >&2; exit 2 ;;
esac

for program in flutter ffmpeg curl shasum ar tar; do
  command -v "$program" >/dev/null || { echo "Missing $program" >&2; exit 2; }
done

fonts=build/cjk/fonts
mkdir -p "$fonts"
out=$(mktemp -d "build/cjk/$os-XXXXXX")
echo "Writing recordings to $out"

# Load these files only inside flutter_tester. HanaMinB supplies the two
# Extension C glyphs missing from Noto Sans CJK.
verified() {
  printf '%s  %s\n' "$2" "$1" | shasum -a 256 -c - >/dev/null 2>&1
}

noto=$fonts/NotoSansCJKsc-Regular.otf
noto_hash=2c76254f6fc379fddfce0a7e84fb5385bb135d3e399294f6eeb6680d0365b74b
if ! verified "$noto" "$noto_hash"; then
  curl -fsSL --retry 3 -o "$out/noto.otf" \
    https://raw.githubusercontent.com/notofonts/noto-cjk/Sans2.004/Sans/OTF/SimplifiedChinese/NotoSansCJKsc-Regular.otf
  verified "$out/noto.otf" "$noto_hash" || { echo 'Noto checksum mismatch' >&2; exit 2; }
  mv "$out/noto.otf" "$noto"
fi

hana=$fonts/HanaMinB.ttf
hana_hash=829543436cdf7b4c6730e2af5806fa406f8ddf0d4b656e0cd49c58d4db1c8d3c
if ! verified "$hana" "$hana_hash"; then
  curl -fsSL --retry 3 -o "$out/hana.deb" \
    https://deb.debian.org/debian/pool/main/f/fonts-hanazono/fonts-hanazono_20170904-3_all.deb
  verified "$out/hana.deb" ead623c26f77cb15874dae03d6f581e890225eacfe3fbe9f0665ecd6f4effd11 \
    || { echo 'Hanazono archive checksum mismatch' >&2; exit 2; }
  ar -p "$out/hana.deb" data.tar.xz | tar -xJOf - ./usr/share/fonts/truetype/hanazono/HanaMinB.ttf > "$out/hana.ttf"
  verified "$out/hana.ttf" "$hana_hash" || { echo 'HanaMinB checksum mismatch' >&2; exit 2; }
  mv "$out/hana.ttf" "$hana"
  rm "$out/hana.deb"
fi

# Preserve failing assertions while still producing clips for every case.
status=0
flutter test --no-pub --reporter expanded --dart-define="CJK_FRAMES=$out/frames" \
  test/new/service/ime/cjk_replay_test.dart >"$out/test.log" 2>&1 || status=$?
grep '^..:.. ' "$out/test.log" || cat "$out/test.log"

cases=33
for ((number = 1; number <= cases; number++)); do
  id=$(printf '%02d' "$number")
  if [[ ! -f "$out/frames/$id/02.png" ]]; then
    echo "Missing recording for case $id. See $out/test.log" >&2
    exit 2
  fi
  # Hold each test checkpoint for two seconds so the captions are readable.
  ffmpeg -nostdin -loglevel error -framerate 1/2 -start_number 1 \
    -i "$out/frames/$id/%02d.png" -vf fps=12 -pix_fmt yuv420p \
    -c:v libx264 -threads 4 -crf 16 -preset veryfast -movflags +faststart "$out/$id.mp4"
  # A small looping preview can be embedded directly in GitHub Markdown.
  ffmpeg -nostdin -loglevel error -framerate 1/2 -start_number 1 \
    -i "$out/frames/$id/%02d.png" \
    -filter_complex 'scale=1008:630:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse=dither=bayer' \
    -loop 0 -final_delay 250 "$out/$id.gif"
  echo "file '$id.mp4'" >> "$out/clips.txt"
done
ffmpeg -nostdin -loglevel error -f concat -i "$out/clips.txt" \
  -c copy -movflags +faststart "$out/all.mp4"
echo "Saved $cases clips, GIF previews and all.mp4 in $out (Flutter test exit code $status)."
exit "$status"
