#!/bin/bash
# Run in a disposable copy because Flutter may migrate Xcode project files.
set -euo pipefail
cd "$(dirname "$0")/.."
for dependency in ffmpeg ffprobe flutter xcrun python3; do
  command -v "$dependency" >/dev/null
done
flutter pub get
flutter build ios --simulator --debug --no-pub -t tool/export_smoke.dart
device=$(xcrun simctl create ReelsExportCheck "${IOS_DEVICE_TYPE:-com.apple.CoreSimulator.SimDeviceType.iPhone-17e}" "${IOS_RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-27-3}")
cleanup() {
  xcrun simctl shutdown "$device" || true
  xcrun simctl delete "$device"
}
trap cleanup EXIT
xcrun simctl bootstatus "$device" -b
bundle=com.allochat.flutterReelsComposerExample
xcrun simctl install "$device" build/ios/iphonesimulator/Runner.app
dir="$(xcrun simctl get_app_container "$device" "$bundle" data)/tmp"
mkdir -p "$dir"
ffmpeg -v error -f lavfi -i testsrc2=s=640x360:r=30 -t 2 -c:v libx264 "$dir/clip.mp4"
ffmpeg -v error -f lavfi -i sine=frequency=440 -t 3 -c:a aac "$dir/music.m4a"
ffmpeg -v error -f lavfi -i sine=frequency=880 -t 1 -c:a aac "$dir/voice.m4a"
xcrun simctl launch "$device" "$bundle"
for ((i=0; i<90; i++)); do
  if [[ -s "$dir/result.txt" ]] && ! grep -q '^running' "$dir/result.txt"; then break; fi
  sleep 1
done
cat "$dir/result.txt"
grep -q 'success, cover: true' "$dir/result.txt"
ffprobe -v error -show_streams -of json "$dir/out.mp4" > "$dir/probe.json"
ffmpeg -v error -i "$dir/out.mp4" -ar 8000 -ac 1 -f s16le "$dir/audio.pcm"
python3 - "$dir" <<'PY'
import array, cmath, json, math, sys
from pathlib import Path
root = Path(sys.argv[1])
tracks = {s['codec_type']: s for s in json.loads((root/'probe.json').read_text())['streams']}
assert (tracks['video']['width'], tracks['video']['height']) == (360, 640)
for key in ('audio','video'):
    assert abs(float(tracks[key]['duration'])-3) < .1
samples = array.array('h', (root/'audio.pcm').read_bytes())
def level(start, frequency):
    block = samples[start:start+3200]
    return abs(sum(x*cmath.exp(2j*math.pi*frequency*i/8000) for i,x in enumerate(block)))/len(block)
assert level(800, 880) > 100 and level(10400, 880) < 20
assert level(800, 440) > 100 and level(19200, 440) > 100
print(' - native export OK')
PY
