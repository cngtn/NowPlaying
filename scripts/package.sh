#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

arch="universal"
version="1.0.0"
build_number="1"
out_dir=".build/dist"
format="dmg"

while [ $# -gt 0 ]; do
    case "$1" in
        --arch) arch="$2"; shift 2 ;;
        --version) version="$2"; shift 2 ;;
        --build-number) build_number="$2"; shift 2 ;;
        --out-dir) out_dir="$2"; shift 2 ;;
        --format) format="$2"; shift 2 ;;
        *)
            echo "Usage: $0 [--arch arm64|x86_64|universal] [--version X.Y.Z] [--build-number N] [--out-dir DIR] [--format dmg|zip]" >&2
            exit 1
            ;;
    esac
done

case "$arch" in
    arm64|x86_64|universal) ;;
    *)
        echo "Unsupported arch: $arch (expected arm64, x86_64, or universal)" >&2
        exit 1
        ;;
esac

case "$format" in
    dmg|zip) ;;
    *)
        echo "Unsupported format: $format (expected dmg or zip)" >&2
        exit 1
        ;;
esac

build_slice() {
    slice="$1"
    echo "==> Building NowPlaying ($slice, release)"
    swift build -c release --arch "$slice" --product NowPlaying
    bin_path="$(swift build -c release --arch "$slice" --show-bin-path)/NowPlaying"
    if [ ! -f "$bin_path" ]; then
        echo "Missing binary for $slice at $bin_path" >&2
        exit 1
    fi
}

ensure_dmgbuild() {
    if command -v dmgbuild >/dev/null 2>&1; then
        dmgbuild_bin="$(command -v dmgbuild)"
        return 0
    fi
    venv=".build/dmg-venv"
    if [ ! -x "$venv/bin/dmgbuild" ]; then
        echo "==> Bootstrapping dmgbuild in $venv"
        python3 -m venv "$venv"
        "$venv/bin/pip" install --quiet --disable-pip-version-check dmgbuild
    fi
    dmgbuild_bin="$venv/bin/dmgbuild"
}

mkdir -p "$out_dir"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

app="$stage/NowPlaying.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

if [ "$arch" = "universal" ]; then
    build_slice arm64
    arm_bin="$(swift build -c release --arch arm64 --show-bin-path)/NowPlaying"
    build_slice x86_64
    x64_bin="$(swift build -c release --arch x86_64 --show-bin-path)/NowPlaying"
    echo "==> Merging universal binary with lipo"
    lipo -create "$arm_bin" "$x64_bin" -output "$app/Contents/MacOS/NowPlaying"
else
    build_slice "$arch"
    slice_bin="$(swift build -c release --arch "$arch" --show-bin-path)/NowPlaying"
    cp "$slice_bin" "$app/Contents/MacOS/NowPlaying"
fi

chmod +x "$app/Contents/MacOS/NowPlaying"
cp "Resources/Info.plist" "$app/Contents/Info.plist"
if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
fi

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $build_number" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"

codesign --force --deep --sign - "$app"
echo "==> Architecture verification:"
lipo -info "$app/Contents/MacOS/NowPlaying"

if [ "$format" = "zip" ]; then
    archive="$out_dir/NowPlaying-${version}-${arch}.zip"
    rm -f "$archive"
    ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"
    echo "==> Packaged $archive"
else
    ensure_dmgbuild
    dmg="$out_dir/NowPlaying-${version}-${arch}.dmg"
    rm -f "$dmg"
    echo "==> Building styled DMG: $dmg"
    "$dmgbuild_bin" \
        -s scripts/dmg_settings.py \
        -D app="$app" \
        -D background="$(pwd)/Resources/dmg-background.tiff" \
        -D icon="$(pwd)/Resources/AppIcon.icns" \
        "NowPlaying" \
        "$dmg"
    echo "==> Packaged $dmg"
fi
