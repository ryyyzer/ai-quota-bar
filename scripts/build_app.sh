#!/bin/bash
set -euo pipefail

if [[ $# -ne 0 ]]; then
    echo "Usage: $0" >&2
    exit 2
fi

cd "$(dirname "$0")/.."
root="$PWD"
dist="$root/dist"
mkdir -p "$dist"
stage="$(mktemp -d "$dist/.AIQuotaBar-build.XXXXXX")"
install_stage=""
trap 'rm -rf "$stage"; if [[ -n "$install_stage" ]]; then rm -rf "$install_stage"; fi' EXIT

app="$stage/AIQuotaBar.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
binary="$app/Contents/MacOS/AIQuotaBar"

build_options=(--configuration release --triple arm64-apple-macosx14.0)
swift build "${build_options[@]}" --product AIQuotaBar
bin_dir="$(swift build "${build_options[@]}" --show-bin-path)"
cp "$bin_dir/AIQuotaBar" "$binary"
if [[ "$(/usr/bin/lipo -archs "$binary")" != "arm64" ]]; then
    echo "Expected an arm64-only executable" >&2
    exit 1
fi

cp Resources/Info.plist "$app/Contents/"
cp Resources/{chatGPT,antigravity,chatGPT-template,antigravity-template}.png "$app/Contents/Resources/"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
/usr/bin/plutil -lint "$app/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"

replace_app() {
    local source="$1" target="$2" backup="$3"
    if [[ -e "$target" || -L "$target" ]]; then
        local identifier
        identifier="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$target/Contents/Info.plist")"
        if [[ "$identifier" != "com.aiquotabar.app" || -L "$target" ]]; then
            echo "Unexpected app at $target" >&2
            return 1
        fi
        mv "$target" "$backup"
    fi
    if ! mv "$source" "$target"; then
        if [[ -e "$backup" ]]; then mv "$backup" "$target"; fi
        return 1
    fi
}

replace_app "$app" "$dist/AIQuotaBar.app" "$stage/previous.app"
install_stage="$(mktemp -d /Applications/.AIQuotaBar-install.XXXXXX)"
/usr/bin/ditto "$dist/AIQuotaBar.app" "$install_stage/AIQuotaBar.app"
replace_app "$install_stage/AIQuotaBar.app" /Applications/AIQuotaBar.app "$install_stage/previous.app"
/usr/bin/codesign --verify --strict /Applications/AIQuotaBar.app
echo "Built $dist/AIQuotaBar.app and installed /Applications/AIQuotaBar.app"
