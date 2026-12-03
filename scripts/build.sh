#!/bin/sh
set -eu

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
    printf '%s\n' 'Build on an Apple silicon Mac using an arm64 shell.' >&2
    exit 1
fi

root="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
staging="$(mktemp -d "${TMPDIR:-/tmp}/starlight-build.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
app_name='星灯圣诞树.app'
bundle="$staging/$app_name"
destination="$root/build/$app_name"

mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$root/build"
cp "$root/Resources/Info.plist" "$bundle/Contents/Info.plist"
cp "$root/Resources/AppIcon.icns" "$bundle/Contents/Resources/AppIcon.icns"

xcrun --sdk macosx swiftc -O -target arm64-apple-macos14.0 \
    -module-cache-path "$root/build/module-cache" \
    "$root"/Sources/*.swift -o "$bundle/Contents/MacOS/StarlightNoel"

codesign --force --sign - "$bundle"
codesign --verify --deep --strict "$bundle"
if [ -e "$destination" ]; then
    mv "$destination" "$staging/previous.app"
fi
if ! ditto --norsrc --noextattr "$bundle" "$destination"; then
    if [ -e "$staging/previous.app" ]; then
        rm -rf "$destination"
        mv "$staging/previous.app" "$destination"
    fi
    exit 1
fi
printf 'Built %s\n' "$destination"
