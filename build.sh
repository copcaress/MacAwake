#!/bin/sh
set -eu
cd "$(dirname "$0")"

name=MacAwake
minimum=13.0
tmp=$(/usr/bin/mktemp -d)
trap '/bin/rm -rf "$tmp"' EXIT HUP INT TERM
app="$tmp/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$tmp/AppIcon.iconset" dist

/usr/bin/python3 - "$tmp/main.swift" <<'PYCODE'
import sys
from pathlib import Path
source = Path('Sources/main.swift').read_text()
watchdog = Path('Sources/watchdog.sh').read_text()
assert '"""#' not in watchdog
Path(sys.argv[1]).write_text(source.replace('WATCHDOG_PLACEHOLDER', '#"""\n' + watchdog + '"""#'))
PYCODE
source="$tmp/main.swift"

sdk=$(xcrun --show-sdk-path)
# Compile both slices. The result runs on Apple silicon and Intel Macs.
for arch in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -O -sdk "$sdk" -target "$arch-apple-macos$minimum" \
        "$source" -o "$tmp/$name-$arch"
done
xcrun lipo -create "$tmp/$name-arm64" "$tmp/$name-x86_64" -output "$app/Contents/MacOS/$name"
cp Info.plist "$app/Contents/Info.plist"

for size in 16 32 128 256 512; do
    /usr/bin/sips -z "$size" "$size" Assets/AppIcon.png --out "$tmp/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    /usr/bin/sips -z "$double" "$double" Assets/AppIcon.png --out "$tmp/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$tmp/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"

/bin/rm -rf "dist/$name.app"
ditto "$app" "dist/$name.app"
/bin/rm -f "dist/$name.zip"
ditto -c -k --sequesterRsrc --keepParent "dist/$name.app" "dist/$name.zip"
printf 'Built and signed: %s\n' "$PWD/dist/$name.app"
printf 'Release archive: %s\n' "$PWD/dist/$name.zip"
