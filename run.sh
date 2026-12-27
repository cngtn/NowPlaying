#!/bin/sh
set -eu
cd "$(dirname "$0")"

config="debug"
mode=""
for arg in "$@"; do
    case "$arg" in
        --release) config="release" ;;
        --build|--check|--probe-live|--install) mode="$arg" ;;
        *)
            echo "Usage: $0 [--release] [--build|--check|--probe-live|--install]" >&2
            exit 1
            ;;
    esac
done

if [ "$mode" = "--install" ]; then
    config="release"
fi

swift build -c "$config" --product NowPlaying
bin_dir="$(swift build -c "$config" --show-bin-path)"
app=".build/NowPlaying.app"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "Resources/Info.plist" "$app/Contents/Info.plist"
if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
fi
cp "$bin_dir/NowPlaying" "$app/Contents/MacOS/NowPlaying"
chmod +x "$app/Contents/MacOS/NowPlaying"
codesign --force --deep --sign - "$app" >/dev/null 2>&1 || true

case "$mode" in
    --build)
        echo "Built $app ($config)"
        exit 0
        ;;
    --check)
        exec "$bin_dir/NowPlaying" --check
        ;;
    --probe-live)
        exec "$app/Contents/MacOS/NowPlaying" --probe-live
        ;;
    --install)
        pkill -x NowPlaying 2>/dev/null || true
        rm -rf "/Applications/NowPlaying.app"
        cp -R "$app" "/Applications/NowPlaying.app"
        codesign --force --deep --sign - "/Applications/NowPlaying.app" >/dev/null 2>&1 || true
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/NowPlaying.app" >/dev/null 2>&1 || true
        echo "Installed /Applications/NowPlaying.app ($config)"
        exit 0
        ;;
    "")
        exec open "$app"
        ;;
esac
